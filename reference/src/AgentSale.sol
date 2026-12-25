// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {IAgentControl, IAgentSale} from "./IAgentHandover.sol";

/// @dev Reference implementation of IAgentSale. No custody of the NFT (the seller approves this contract; the transfer happens inside `buy`), no owner, no fee, no upgrade.
contract AgentSale is IAgentSale {
    IAgentControl public immutable control;
    address public immutable identity;        // the ERC-8004 identity registry, read for `getAgentWallet`
    uint64 public constant MAX_LISTING = 30 days;
    uint256 private constant TRANSFER_GAS = 200_000;

    mapping(uint256 => Listing) private _listings;
    mapping(address => uint256) private _owed;
    mapping(address => mapping(address => uint256)) private _credit;
    uint256 private _lock = 1;

    constructor(IAgentControl control_, address identity_) { control = control_; identity = identity_; }

    modifier nonReentrant() { if (_lock != 1) revert Reentrant(); _lock = 2; _; _lock = 1; }

    function supportsInterface(bytes4 i) external pure returns (bool) { return i == 0x01ffc9a7 || i == type(IAgentSale).interfaceId; }

    function listingOf(uint256 agentId) external view returns (Listing memory) { return _listings[agentId]; }

    // ---------------------------------------------------------------- snapshot
    /// @dev A clean address word (high 96 bits zero), else zero. Never reverts on dirty return data.
    function _addr(bool ok, bytes memory r) private pure returns (address a) {
        if (ok && r.length == 32) { uint256 w = abi.decode(r, (uint256)); if (w <= type(uint160).max) a = address(uint160(w)); }
    }

    function _wallet(uint256 agentId) internal view returns (address w) {
        (bool ok, bytes memory r) = identity.staticcall{gas: 50_000}(abi.encodeWithSignature("getAgentWallet(uint256)", agentId));
        return _addr(ok, r);
    }

    /// @dev The ERC-8004 token's own owner. For an agent controlled through an ERC-8217 binding this can differ from the controller; the buyer sees it in the snapshot.
    function _agentTokenOwner(uint256 agentId) internal view returns (address o) {
        (bool ok, bytes memory r) = identity.staticcall{gas: 150_000}(abi.encodeWithSelector(0x6352211e, agentId));
        return _addr(ok, r);
    }

    function _controlTokenOrZero(uint256 agentId) internal view returns (address nft, uint256 tid) {
        try control.controlToken(agentId) returns (address n, uint256 t) { return (n, t); } catch { return (address(0), 0); }
    }

    function _open(address market, uint256 agentId) internal view returns (uint256 n) {
        (bool ok, bytes memory r) = market.staticcall{gas: 50_000}(abi.encodeWithSignature("openJobsOf(uint256)", agentId));
        if (!ok || r.length != 32) revert BadListing();           // a market that cannot answer cannot be vouched for
        n = abi.decode(r, (uint256));
    }

    /// @dev ERC-8004 agent URI (the registry is an ERC-721, so `tokenURI`) hashed; unreadable = hash of nothing.
    function _uriHash(uint256 agentId) internal view returns (bytes32) {
        (bool ok, bytes memory r) = identity.staticcall{gas: 1_000_000}(abi.encodeWithSelector(0xc87b56dd, agentId));
        if (!ok) revert BadListing();     // an unreadable URI must not hash like "no value": two different oversized URIs would give the same snapshot
        return keccak256(r);
    }

    /// @dev Hash of the ERC-8004 metadata values for the keys the buyer cares about (`getMetadata(uint256,string)`).
    function _metaHash(uint256 agentId, string[] calldata keys) internal view returns (bytes32 h) {
        for (uint256 i; i < keys.length; i++) {
            (bool ok, bytes memory r) = identity.staticcall{gas: 1_000_000}(abi.encodeWithSignature("getMetadata(uint256,string)", agentId, keys[i]));
            if (!ok) revert BadListing();   // same rule as the URI: a value that cannot be read cannot be vouched for
            h = keccak256(abi.encode(h, keys[i], keccak256(r)));
        }
    }

    /// @dev URI and listed metadata only (the wallet is cleared by an ERC-8004 transfer, so it is not compared).
    function _contentHash(uint256 agentId, string[] calldata keys) internal view returns (bytes32) {
        return keccak256(abi.encode(_uriHash(agentId), _metaHash(agentId, keys)));
    }

    function _listingHash(uint256 agentId) internal view returns (bytes32) {
        Listing storage l = _listings[agentId];
        return keccak256(abi.encode(l.seller, l.token, l.price, l.expiresAt, l.onlyBuyer));
    }

    /// @dev ERC-8217 `bindingHashOf(agentId)` read from the control contract's binding singleton, so the buyer also pins the exact registration (standard, bound address, token id). Zero when there is no singleton, the agent is unbound or the read fails.
    function _bindingHash(uint256 agentId) internal view returns (bytes32 h) {
        (bool ok, bytes memory r) = address(control).staticcall{gas: 50_000}(abi.encodeWithSignature("binding8217()"));
        address b = _addr(ok, r);
        if (b == address(0) || b.code.length == 0) return bytes32(0);
        (ok, r) = b.staticcall{gas: 100_000}(abi.encodeWithSignature("bindingHashOf(uint256)", agentId));
        if (ok && r.length == 32) h = abi.decode(r, (bytes32));
    }

    function _whoHash(uint256 agentId) internal view returns (bytes32) {
        (address nft, uint256 tid) = _controlTokenOrZero(agentId);
        return keccak256(abi.encode(block.chainid, address(this), agentId, nft, tid, control.controllerOf(agentId), _agentTokenOwner(agentId), _bindingHash(agentId)));
    }

    function _stateHash(uint256 agentId, string[] calldata metadataKeys) internal view returns (bytes32) {
        return keccak256(abi.encode(control.epochOf(agentId), control.operatorChanges(agentId), _wallet(agentId), _uriHash(agentId), _metaHash(agentId, metadataKeys)));
    }

    function _workHash(uint256 agentId, address[] calldata markets) internal view returns (bytes32) {
        uint256[] memory open = new uint256[](markets.length);
        for (uint256 i; i < markets.length; i++) open[i] = _open(markets[i], agentId);
        return keccak256(abi.encode(markets, open));
    }

    /// @dev Built from four hashes (who controls it, its state, its work, the listing) so each piece stays readable and the stack shallow.
    function snapshotOf(uint256 agentId, address[] calldata markets, string[] calldata metadataKeys) public view returns (bytes32) {
        return keccak256(abi.encode(_whoHash(agentId), _stateHash(agentId, metadataKeys), _workHash(agentId, markets), _listingHash(agentId)));
    }

    // ---------------------------------------------------------------- listing
    function _approved(address nft, uint256 tid, address owner) internal view returns (bool) {
        (bool ok, bytes memory r) = nft.staticcall{gas: 50_000}(abi.encodeWithSignature("getApproved(uint256)", tid));
        if (ok && r.length == 32 && abi.decode(r, (address)) == address(this)) return true;
        (ok, r) = nft.staticcall{gas: 50_000}(abi.encodeWithSignature("isApprovedForAll(address,address)", owner, address(this)));
        return ok && r.length == 32 && abi.decode(r, (uint256)) == 1;
    }

    function list(uint256 agentId, address token, uint256 price, uint64 expiresAt, address onlyBuyer) external nonReentrant {
        control.sync(agentId);
        if (control.controllerOf(agentId) != msg.sender || msg.sender == address(0)) revert NotSeller();
        if ((token != address(0) && token.code.length == 0) || price == 0 || expiresAt <= block.timestamp || expiresAt > block.timestamp + MAX_LISTING || onlyBuyer == msg.sender) revert BadListing();
        (address nft, uint256 tid) = control.controlToken(agentId);
        if (!_approved(nft, tid, msg.sender)) revert NotApproved();
        _listings[agentId] = Listing(msg.sender, token, price, expiresAt, onlyBuyer);
        emit Listed(agentId, msg.sender, token, price, expiresAt, onlyBuyer);
    }

    /// @dev The seller can cancel at any time; anyone can cancel a listing that has expired or whose seller no longer controls the agent.
    function cancel(uint256 agentId) external nonReentrant {
        Listing memory l = _listings[agentId];
        if (l.seller == address(0)) revert NoListing();
        if (msg.sender != l.seller && block.timestamp < l.expiresAt) {
            address c = control.controllerOf(agentId);
            if (c == l.seller || c == address(0)) revert NotSeller();   // a stranger may cancel only when the controller is readable and is someone else
        }
        delete _listings[agentId];
        emit ListingCancelled(agentId, msg.sender);
    }

    // ---------------------------------------------------------------- purchase
    function buy(uint256 agentId, bytes32 expectedSnapshot, address[] calldata markets, string[] calldata metadataKeys, uint256 maxPrice) external payable nonReentrant {
        Listing memory l = _listings[agentId];
        (uint64 epochBefore, bool bound) = _preflight(agentId, l, expectedSnapshot, markets, metadataKeys, maxPrice);
        delete _listings[agentId];                                            // effects first
        bytes32 contentBefore = _contentHash(agentId, metadataKeys);
        _pull(l.token, msg.sender, l.price);
        _handover(agentId, l, bound);
        if (_contentHash(agentId, metadataKeys) != contentBefore) revert Stale();   // a payment token or control NFT called back and changed the URI or metadata after the snapshot check
        _complete(agentId, l, epochBefore, expectedSnapshot);
    }

    function _complete(uint256 agentId, Listing memory l, uint64 epochBefore, bytes32 snapshot) internal {
        uint64 epochAfter = control.sync(agentId);
        emit AgentSold(agentId, l.seller, msg.sender, l.token, l.price, epochBefore, epochAfter, snapshot);
        _send(agentId, l.token, l.seller, l.price);
    }

    /// @dev Everything that can be checked without moving anything. Returns the epoch before the sale and whether the agent is controlled through a bound NFT (so the ERC-8004 token must travel too).
    function _preflight(uint256 agentId, Listing memory l, bytes32 expectedSnapshot, address[] calldata markets, string[] calldata metadataKeys, uint256 maxPrice) internal returns (uint64 epochBefore, bool bound) {
        if (l.seller == address(0)) revert NoListing();
        if (block.timestamp >= l.expiresAt) revert ListingExpired();
        if (l.onlyBuyer != address(0) && l.onlyBuyer != msg.sender) revert NotForYou();
        if (msg.sender == l.seller) revert NotForYou();
        if (l.price > maxPrice) revert PriceTooHigh();
        epochBefore = control.sync(agentId);
        if (control.controllerOf(agentId) != l.seller) revert Stale();
        bytes32 actual = snapshotOf(agentId, markets, metadataKeys);
        if (actual != expectedSnapshot) revert SnapshotMismatch(expectedSnapshot, actual);
        for (uint256 i; i < markets.length; i++) { uint256 n = _open(markets[i], agentId); if (n != 0) revert OpenJobs(markets[i], n); }
        (address nft, uint256 tid) = control.controlToken(agentId);
        bound = !(nft == identity && tid == agentId);   // a control token that is another token of the same registry is still a bound agent
        if (bound) {   // the ERC-8004 token must be the seller's and travel with the bound NFT: nobody else may keep authority over the agent's URI, metadata and wallet
            if (_agentTokenOwner(agentId) != l.seller) revert AgentTokenNotWithSeller();
            if (!_approved(identity, agentId, l.seller)) revert NotApproved();
        }
    }

    /// @dev Moves the control token and, for a bound agent, the ERC-8004 token. Reverts unless both really moved.
    function _handover(uint256 agentId, Listing memory l, bool bound) internal {
        (address nft, uint256 tid) = control.controlToken(agentId);
        if (!_approved(nft, tid, l.seller)) revert NotApproved();
        (bool ok,) = nft.call(abi.encodeWithSignature("transferFrom(address,address,uint256)", l.seller, msg.sender, tid));
        if (!ok || control.controllerOf(agentId) != msg.sender) revert Stale();   // the NFT really moved, or nothing happened
        if (bound) {
            (ok,) = identity.call(abi.encodeWithSignature("transferFrom(address,address,uint256)", l.seller, msg.sender, agentId));
            if (!ok || _agentTokenOwner(agentId) != msg.sender) revert Stale();
        }
    }

    // ---------------------------------------------------------------- money: same pattern as the work escrow (balance-delta pull, credit fallback)
    function owed(address token) external view returns (uint256) { return _owed[token]; }
    function claimable(address token, address account) external view returns (uint256) { return _credit[token][account]; }

    /// @dev ETH when `token == address(0)`: exactly `amount` must arrive as msg.value. Any other token: balance-delta pull, and no ETH may come with it.
    function _pull(address token, address from, uint256 amount) internal {
        if (token == address(0)) {
            if (msg.value != amount) revert BadToken();
            _owed[token] += amount;
            if (address(this).balance < _owed[token]) revert Insolvent();
            return;
        }
        if (msg.value != 0) revert BadToken();
        (, bytes memory b0) = token.staticcall(abi.encodeWithSelector(0x70a08231, address(this)));
        uint256 before = abi.decode(b0, (uint256));
        (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(0x23b872dd, from, address(this), amount));
        if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert BadToken();
        (, bytes memory b1) = token.staticcall(abi.encodeWithSelector(0x70a08231, address(this)));
        if (abi.decode(b1, (uint256)) - before != amount) revert BadToken();
        _owed[token] += amount;
        if (abi.decode(b1, (uint256)) < _owed[token]) revert Insolvent();
    }

    function _bal(address token) private view returns (uint256) {
        if (token == address(0)) return address(this).balance;
        (bool ok, bytes memory r) = token.staticcall{gas: 30_000}(abi.encodeWithSelector(0x70a08231, address(this)));
        return (ok && r.length == 32) ? abi.decode(r, (uint256)) : type(uint256).max;
    }

    /// @dev Same rule as the work escrow: a transfer that succeeds with an odd return value is judged by the balance, so funds that left are never also credited.
    function _send(uint256 agentId, address token, address to, uint256 amount) internal {
        bool ok;
        if (token == address(0)) {
            (ok,) = to.call{value: amount, gas: TRANSFER_GAS}("");
        } else {
            uint256 b0 = _bal(token);
            bool dirty; bytes memory data = abi.encodeWithSelector(0xa9059cbb, to, amount); uint256 g = TRANSFER_GAS;
            assembly {
                ok := call(g, token, 0, add(data, 32), mload(data), 0, 32)
                if ok { let n := returndatasize() if n { dirty := iszero(and(eq(n, 32), eq(mload(0), 1))) } }
            }
            if (ok && dirty) {
                uint256 b1 = _bal(token);
                ok = b0 != type(uint256).max && b1 != type(uint256).max && b0 >= b1 && b0 - b1 == amount;
            }
        }
        if (ok) _owed[token] -= amount; else { _credit[token][to] += amount; emit Credited(agentId, token, to, amount); }
    }

    function withdraw(address token, address to) external nonReentrant {
        uint256 a = _credit[token][msg.sender];
        if (a == 0) revert NothingOwed();
        _credit[token][msg.sender] = 0; _owed[token] -= a;
        if (token == address(0)) {
            (bool sent,) = to.call{value: a}("");
            if (!sent) revert BadToken();
        } else {
            (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(0xa9059cbb, to, a));
            if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert BadToken();
        }
        emit Withdrawn(token, msg.sender, to, a);
    }
}
