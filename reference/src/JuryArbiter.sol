// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork} from "./ITokyoWork.sol";

/// @notice Where the arbiter gets its random word. Any VRF (or any other source) can sit behind this; the arbiter does not depend on one provider.
///         The source MUST later call `JuryArbiter.fulfillRandomness(requestId, word)` from the address named at deployment.
interface IRandomnessSource {
    function requestRandomness(uint256 salt) external returns (uint256 requestId);
}

/// @title JuryArbiter: a separate arbiter for TokyoWork-style markets. Commit-reveal votes, a drawn panel, an appeal to a fresh panel, and slashing of bonded jurors.
/// @dev What it does and does not guarantee (read before relying on it):
///      - Votes are hidden until the commit window closes, so a juror cannot copy another juror's vote. A commitment is bound to the juror's address, so copying the bytes is useless.
///      - Panel selection uses a random word. With a VRF source the word comes with that VRF's own proof; THIS CONTRACT ONLY CHECKS WHO DELIVERED THE WORD, it does not verify any proof.
///        If the source does not answer in time, anyone may use the block-hash fallback. That fallback is WEAKER: a block producer can influence or withhold one block hash. Every draw is flagged `weak` in its event.
///      - The panel is drawn from jurors who bonded before the draw request. Nothing here stops one person bonding as many jurors as they can fund (sybil): the bond is the only cost.
///      - Commit-reveal does not stop bribery: a juror can show a briber the salt. The outcome is the median of revealed votes, so a bribed minority cannot move it past the honest votes, and either party may appeal to a fresh panel.
///      - A case needs the whole process (two rounds plus the appeal window) to fit inside the job's ruling window; otherwise it cannot open and the market's normal lapse payout applies.
contract JuryArbiter {
    // ------------------------------------------------------------------ config
    ITokyoWork public immutable market;
    address public immutable bondToken;
    address public immutable randomSource;       // zero = no VRF configured: only the weak fallback draw exists
    address public immutable sink;               // receives the part of a slash that is not paid out; fixed at deployment
    uint256 public immutable minStake;
    uint256 public immutable missedSlash;        // taken from a seated juror who does not reveal
    uint256 public immutable caseFee;            // paid by whoever opens the case, shared by the round-1 jurors who reveal
    uint256 public immutable appealBond;         // paid by the appellant; refunded if the appeal changes the outcome
    uint8   public immutable seats1; uint8 public immutable quorum1;
    uint8   public immutable seats2; uint8 public immutable quorum2;
    uint40  public immutable commitWindow; uint40 public immutable revealWindow; uint40 public immutable appealWindow;
    uint40  public immutable randomTimeout;      // wait for the random source before the weak fallback is allowed
    uint40  public immutable weakWindow;         // time allowed for the two-step weak draw
    uint16  public constant APPEAL_TOLERANCE_BPS = 500;   // an appeal "changes the outcome" if the two medians differ by more than this
    uint256 public constant UNSTAKE_DELAY = 45 days;      // longer than any ruling window (30 days) so a juror cannot leave before a case they sit on ends
    uint256 public constant WEAK_DELAY = 5;               // blocks between the weak-draw request and the block whose hash is used
    uint256 public constant WEAK_EXPIRY = 200;            // the hash must be used within this many blocks after that

    bytes32 private constant _COMMIT_TAG = keccak256("TokyoJury.vote.v1");
    bytes32 private constant _DOMAIN_TYPEHASH = keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant _COMMIT_TYPEHASH = keccak256("Commit(bytes32 id,uint8 round,address juror,bytes32 commitment)");
    bytes32 private immutable _DOMAIN;

    // ------------------------------------------------------------------ state
    struct Juror { uint128 stake; uint64 unlockAt; bool inPool; }
    mapping(address => Juror) public jurors;
    mapping(address => uint256) private _poolIndexPlus1;
    address[] public pool;                                   // append-only; an entry can be inactive
    mapping(address => uint256) public credit;               // fees and slash shares waiting to be withdrawn, in bondToken

    struct Seat { bool seated; bool voided; bool revealed; uint16 vote; bytes32 commitment; }
    struct Round {
        uint8 phase;          // 0 none, 1 drawing, 2 seated (commit then reveal), 3 failed, 4 decided
        bool weak;
        uint40 requestedAt; uint40 commitEnd; uint40 revealEnd;
        uint64 requestBlock; uint32 poolLen;
        uint16 outcomeBps; uint8 revealed;
        address[] seats;
    }
    struct Case {
        bool open; bool appealed; bool done;
        uint8 round;          // 1 or 2
        uint40 appealEnd;
        address appellant;
        uint256 pot;          // fee + slashes + forfeited appeal bond waiting to be paid to the jurors who reveal
    }
    mapping(bytes32 => Case) public cases;
    mapping(bytes32 => mapping(uint8 => Round)) private _rounds;
    mapping(bytes32 => mapping(uint8 => mapping(address => Seat))) private _seat;
    mapping(uint256 => bytes32) private _requestCase;        // random request id => case
    mapping(uint256 => uint8) private _requestRound;

    event Bonded(address indexed juror, uint256 amount, uint256 stake);
    event UnstakeRequested(address indexed juror, uint64 unlockAt);
    event StakeWithdrawn(address indexed juror, uint256 amount);
    event CaseOpened(bytes32 indexed id, address indexed opener);
    event DrawRequested(bytes32 indexed id, uint8 round, uint256 requestId, bool weak);
    event DrawPinned(bytes32 indexed id, uint8 round, address[] seats, bool weak);
    event DrawFailed(bytes32 indexed id, uint8 round);
    event Committed(bytes32 indexed id, uint8 round, address indexed juror, bytes32 commitment);
    event Revealed(bytes32 indexed id, uint8 round, address indexed juror, uint16 workerBps);
    event Missed(bytes32 indexed id, uint8 round, address indexed juror, uint256 slashed);
    event RoundSettled(bytes32 indexed id, uint8 round, bool decided, uint16 workerBps);
    event Appealed(bytes32 indexed id, address indexed appellant);
    event Equivocation(bytes32 indexed id, uint8 round, address indexed juror, address indexed reporter, uint256 slashed);
    event Ruled(bytes32 indexed id, uint16 workerBps);

    error NotJuror(); error BadAmount(); error StillLocked(); error NotOpenable(); error WindowTooShort(); error AlreadyOpen(); error NotOpen();
    error BadPhase(); error TooEarly(); error TooLate(); error NoSource(); error OnlySource(); error NotSeated(); error AlreadyCommitted();
    error BadReveal(); error NotParty(); error NothingToPay(); error BadProof(); error TransferFailed(); error NoOutcome();

    struct Config {
        address bondToken; address randomSource; address sink;
        uint256 minStake; uint256 missedSlash; uint256 caseFee; uint256 appealBond;
        uint8 seats1; uint8 quorum1; uint8 seats2; uint8 quorum2;
        uint40 commitWindow; uint40 revealWindow; uint40 appealWindow; uint40 randomTimeout; uint40 weakWindow;
    }

    constructor(ITokyoWork market_, Config memory c) {
        require(c.sink != address(0) && c.bondToken.code.length > 0 && c.missedSlash <= c.minStake && c.minStake > 0, "config");
        require(c.seats1 >= 3 && c.quorum1 > c.seats1 / 2 && c.quorum1 <= c.seats1 && c.seats2 > c.seats1 && c.quorum2 > c.seats2 / 2 && c.quorum2 <= c.seats2, "seats");
        require(c.commitWindow > 0 && c.revealWindow > 0 && c.appealWindow > 0 && c.weakWindow > 0, "windows");
        market = market_; bondToken = c.bondToken; randomSource = c.randomSource; sink = c.sink;
        minStake = c.minStake; missedSlash = c.missedSlash; caseFee = c.caseFee; appealBond = c.appealBond;
        seats1 = c.seats1; quorum1 = c.quorum1; seats2 = c.seats2; quorum2 = c.quorum2;
        commitWindow = c.commitWindow; revealWindow = c.revealWindow; appealWindow = c.appealWindow; randomTimeout = c.randomTimeout; weakWindow = c.weakWindow;
        _DOMAIN = keccak256(abi.encode(_DOMAIN_TYPEHASH, keccak256("TokyoJury"), keccak256("1"), block.chainid, address(this)));
    }

    // ------------------------------------------------------------------ jurors and bonds
    /// @notice Bond tokens to be eligible for panels. Anyone can bond; the only barrier is the stake.
    function bond(uint256 amount) external {
        Juror storage j = jurors[msg.sender];
        if (amount == 0 || j.unlockAt != 0) revert BadAmount();
        _pull(msg.sender, amount);
        j.stake += uint128(amount);
        if (j.stake >= minStake && !j.inPool) {
            j.inPool = true;
            if (_poolIndexPlus1[msg.sender] == 0) { pool.push(msg.sender); _poolIndexPlus1[msg.sender] = pool.length; }
        }
        emit Bonded(msg.sender, amount, j.stake);
    }

    /// @notice Leave the pool. The stake stays slashable until `UNSTAKE_DELAY` has passed.
    function requestUnstake() external {
        Juror storage j = jurors[msg.sender];
        if (j.stake == 0 || j.unlockAt != 0) revert BadAmount();
        j.inPool = false; j.unlockAt = uint64(block.timestamp + UNSTAKE_DELAY);
        emit UnstakeRequested(msg.sender, j.unlockAt);
    }

    function withdrawStake() external {
        Juror storage j = jurors[msg.sender];
        if (j.unlockAt == 0 || block.timestamp < j.unlockAt) revert StillLocked();
        uint256 a = j.stake; j.stake = 0; j.unlockAt = 0;
        if (a == 0) revert BadAmount();
        _push(msg.sender, a);
        emit StakeWithdrawn(msg.sender, a);
    }

    function withdrawCredit(address to) external {
        uint256 a = credit[msg.sender];
        if (a == 0) revert NothingToPay();
        credit[msg.sender] = 0;
        _push(to, a);
    }

    function poolLength() external view returns (uint256) { return pool.length; }

    // ------------------------------------------------------------------ a case
    /// @notice Anyone, for a job that is Disputed and names this contract as arbiter. The opener pays `caseFee`.
    function openCase(bytes32 id) external {
        Case storage c = cases[id];
        if (c.open) revert AlreadyOpen();
        ITokyoWork.Job memory j = market.getJob(id);
        if (j.status != ITokyoWork.Status.Disputed || j.terms.arbiter != address(this)) revert NotOpenable();
        if (_timeLeft(j) < _caseBudget()) revert WindowTooShort();
        if (caseFee > 0) { _pull(msg.sender, caseFee); c.pot = caseFee; }
        c.open = true; c.round = 1;
        emit CaseOpened(id, msg.sender);
    }

    function _roundBudget() internal view returns (uint256) { return uint256(randomTimeout) + weakWindow + commitWindow + revealWindow; }
    function _caseBudget() internal view returns (uint256) { return 2 * _roundBudget() + appealWindow; }
    function _timeLeft(ITokyoWork.Job memory j) internal view returns (uint256) {
        uint256 end = uint256(j.stateAt) + j.terms.rulingWindow;
        return end > block.timestamp ? end - block.timestamp : 0;
    }

    // ------------------------------------------------------------------ drawing a panel
    /// @notice Ask the random source for a word. Callable by anyone once per round (again only after a failed draw).
    function startDraw(bytes32 id) external {
        if (randomSource == address(0)) revert NoSource();
        Case storage c = cases[id]; Round storage r = _rounds[id][c.round];
        _checkDrawable(id, c, r);
        r.phase = 1; r.weak = false; r.requestedAt = uint40(block.timestamp); r.poolLen = uint32(pool.length);
        // A source that cannot take the request (for example an unfunded wrapper) must not stall the case: the round waits like an unanswered request,
        // and after `randomTimeout` the weaker fallback opens.
        uint256 rid;
        try IRandomnessSource(randomSource).requestRandomness(uint256(id)) returns (uint256 got) { rid = got; } catch { rid = 0; }
        if (rid != 0) { _requestCase[rid] = id; _requestRound[rid] = c.round; }
        emit DrawRequested(id, c.round, rid, false);
    }

    /// @notice Called by the random source with the word. Only the address named at deployment may call it.
    function fulfillRandomness(uint256 requestId, uint256 word) external {
        if (msg.sender != randomSource) revert OnlySource();
        bytes32 id = _requestCase[requestId]; uint8 rd = _requestRound[requestId];
        Round storage r = _rounds[id][rd];
        if (id == bytes32(0) || r.phase != 1 || r.weak || cases[id].round != rd) return;   // stale or replayed: ignore, never revert into the source
        _requestCase[requestId] = bytes32(0);
        _pin(id, rd, word, false);
    }

    /// @notice WEAKER fallback, step 1. Allowed if there is no random source, or the source has not answered within `randomTimeout`.
    function startWeakDraw(bytes32 id) external {
        Case storage c = cases[id]; Round storage r = _rounds[id][c.round];
        if (randomSource != address(0)) {
            bool waiting = r.phase == 1 && !r.weak && block.timestamp >= uint256(r.requestedAt) + randomTimeout;
            bool expiredWeak = r.phase == 1 && r.weak && block.number > uint256(r.requestBlock) + WEAK_DELAY + WEAK_EXPIRY;
            if (!waiting && !expiredWeak) revert TooEarly();
            r.phase = 0;
        } else if (r.phase == 1 && r.weak && block.number > uint256(r.requestBlock) + WEAK_DELAY + WEAK_EXPIRY) {
            r.phase = 0;
        }
        _checkDrawable(id, c, r);
        r.phase = 1; r.weak = true; r.requestedAt = uint40(block.timestamp); r.requestBlock = uint64(block.number); r.poolLen = uint32(pool.length);
        emit DrawRequested(id, c.round, 0, true);
    }

    /// @notice WEAKER fallback, step 2: uses the hash of a block `WEAK_DELAY` blocks after the request.
    function pinWeakDraw(bytes32 id) external {
        Case storage c = cases[id]; Round storage r = _rounds[id][c.round];
        if (r.phase != 1 || !r.weak) revert BadPhase();
        uint256 target = uint256(r.requestBlock) + WEAK_DELAY;
        if (block.number <= target) revert TooEarly();
        if (block.number > target + WEAK_EXPIRY) revert TooLate();
        _pin(id, c.round, uint256(blockhash(target)), true);
    }

    function _checkDrawable(bytes32 id, Case storage c, Round storage r) internal view {
        if (!c.open || c.done) revert NotOpen();
        if (r.phase != 0) revert BadPhase();
        ITokyoWork.Job memory j = market.getJob(id);
        if (j.status != ITokyoWork.Status.Disputed) revert NotOpen();
        uint256 need = c.round == 1 ? _caseBudget() : _roundBudget();
        if (_timeLeft(j) < need) revert WindowTooShort();
    }

    function _pin(bytes32 id, uint8 rd, uint256 word, bool weak) internal {
        Round storage r = _rounds[id][rd];
        ITokyoWork.Job memory j = market.getJob(id);
        uint8 n = rd == 1 ? seats1 : seats2;
        uint256 len = r.poolLen; uint8 found;
        if (len >= n) {
            for (uint256 i; i < uint256(n) * 8 && found < n; i++) {
                address a = pool[uint256(keccak256(abi.encode(word, id, rd, i))) % len];
                if (!_eligible(a, j, id, rd)) continue;
                _seat[id][rd][a].seated = true; r.seats.push(a); found++;
            }
        }
        if (found < n) {                                   // could not fill the panel: undo, allow a new draw
            for (uint256 k; k < r.seats.length; k++) _seat[id][rd][r.seats[k]].seated = false;
            delete r.seats; r.phase = 0; r.weak = false;
            emit DrawFailed(id, rd);
            return;
        }
        r.phase = 2; r.weak = weak;
        r.commitEnd = uint40(block.timestamp + commitWindow); r.revealEnd = r.commitEnd + revealWindow;
        emit DrawPinned(id, rd, r.seats, weak);
    }

    function _eligible(address a, ITokyoWork.Job memory j, bytes32 id, uint8 rd) internal view returns (bool) {
        Juror storage jr = jurors[a];
        if (!jr.inPool || jr.stake < minStake || jr.unlockAt != 0) return false;
        if (a == j.poster || a == j.worker || _isMemberOf(j.worker, a)) return false;
        if (_seat[id][rd][a].seated) return false;                                  // already on this panel
        if (rd == 2 && _seat[id][1][a].seated) return false;                        // an appeal panel is a fresh set
        return true;
    }

    function _isMemberOf(address group, address who) internal view returns (bool) {
        if (group.code.length == 0) return false;
        (bool ok, bytes memory r) = group.staticcall{gas: 30_000}(abi.encodeWithSelector(0xa230c524, who));
        return ok && r.length == 32 && abi.decode(r, (uint256)) == 1;
    }

    // ------------------------------------------------------------------ commit, reveal
    function commitmentOf(bytes32 id, uint8 round, address juror, uint16 workerBps, bytes32 salt) public view returns (bytes32) {
        return keccak256(abi.encode(_COMMIT_TAG, address(this), id, round, juror, workerBps, salt));
    }

    function commitDigest(bytes32 id, uint8 round, address juror, bytes32 commitment) public view returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x01", _DOMAIN, keccak256(abi.encode(_COMMIT_TYPEHASH, id, round, juror, commitment))));
    }

    function commit(bytes32 id, bytes32 commitment) external { _commit(id, msg.sender, commitment); }

    /// @notice Submit a juror's signed commitment on their behalf (so they need no gas). The signature is what `reportEquivocation` later uses.
    function commitFor(bytes32 id, address juror, bytes32 commitment, bytes calldata sig) external {
        Case storage c = cases[id];
        if (_recover(commitDigest(id, c.round, juror, commitment), sig) != juror) revert BadProof();
        _commit(id, juror, commitment);
    }

    function _commit(bytes32 id, address juror, bytes32 commitment) internal {
        Case storage c = cases[id]; Round storage r = _rounds[id][c.round]; Seat storage s = _seat[id][c.round][juror];
        if (r.phase != 2) revert BadPhase();
        if (!s.seated || s.voided) revert NotSeated();
        if (block.timestamp >= r.commitEnd) revert TooLate();
        if (s.commitment != bytes32(0) || commitment == bytes32(0)) revert AlreadyCommitted();
        s.commitment = commitment;
        emit Committed(id, c.round, juror, commitment);
    }

    function reveal(bytes32 id, uint16 workerBps, bytes32 salt) external {
        Case storage c = cases[id]; Round storage r = _rounds[id][c.round]; Seat storage s = _seat[id][c.round][msg.sender];
        if (r.phase != 2) revert BadPhase();
        if (block.timestamp < r.commitEnd) revert TooEarly();                       // nothing is revealed while commits are still open
        if (block.timestamp >= r.revealEnd) revert TooLate();
        if (!s.seated || s.voided || s.revealed || s.commitment == bytes32(0)) revert NotSeated();
        if (workerBps > 10_000 || commitmentOf(id, c.round, msg.sender, workerBps, salt) != s.commitment) revert BadReveal();
        s.revealed = true; s.vote = workerBps; r.revealed++;
        emit Revealed(id, c.round, msg.sender, workerBps);
    }

    // ------------------------------------------------------------------ settle a round, appeal, finalize
    function settleRound(bytes32 id) external {
        Case storage c = cases[id]; uint8 rd = c.round; Round storage r = _rounds[id][rd];
        if (r.phase != 2) revert BadPhase();
        if (block.timestamp < r.revealEnd) revert TooEarly();
        uint8 quorum = rd == 1 ? quorum1 : quorum2;
        uint256 slashedTotal;
        for (uint256 i; i < r.seats.length; i++) {
            address a = r.seats[i]; Seat storage s = _seat[id][rd][a];
            if (s.revealed) continue;
            uint256 cut = s.voided ? 0 : _slash(a, missedSlash);
            slashedTotal += cut;
            emit Missed(id, rd, a, cut);
        }
        c.pot += slashedTotal;
        if (r.revealed < quorum) {                                                  // not enough honest reveals: no ruling from this round
            r.phase = 3; c.done = true;
            if (c.pot > 0) { uint256 p = c.pot; c.pot = 0; _credit(sink, p); }
            emit RoundSettled(id, rd, false, 0);
            return;
        }
        r.outcomeBps = _median(id, rd); r.phase = 4;
        _payRevealers(id, rd, c.pot); c.pot = 0;
        if (rd == 1) c.appealEnd = uint40(block.timestamp + appealWindow);
        emit RoundSettled(id, rd, true, r.outcomeBps);
    }

    /// @notice The poster, the worker (or a member of a team worker) may appeal once, within the appeal window, to a fresh panel. Costs `appealBond`.
    function appeal(bytes32 id) external {
        Case storage c = cases[id];
        if (!c.open || c.done || c.round != 1 || _rounds[id][1].phase != 4) revert BadPhase();
        if (block.timestamp >= c.appealEnd) revert TooLate();
        ITokyoWork.Job memory j = market.getJob(id);
        if (msg.sender != j.poster && msg.sender != j.worker && !_isMemberOf(j.worker, msg.sender)) revert NotParty();
        if (_timeLeft(j) < _roundBudget()) revert WindowTooShort();
        if (appealBond > 0) _pull(msg.sender, appealBond);
        c.appealed = true; c.appellant = msg.sender; c.round = 2;
        emit Appealed(id, msg.sender);
    }

    /// @notice Apply the result to the market. Round 1 after the appeal window with no appeal; round 2 as soon as it is settled.
    function finalize(bytes32 id) external {
        Case storage c = cases[id];
        if (!c.open || c.done) revert NotOpen();
        uint16 bps;
        if (c.round == 1) {
            Round storage r1 = _rounds[id][1];
            if (r1.phase != 4) revert NoOutcome();
            if (block.timestamp < c.appealEnd) revert TooEarly();
            bps = r1.outcomeBps;
        } else {
            Round storage r2 = _rounds[id][2];
            if (r2.phase != 4) revert NoOutcome();
            bps = r2.outcomeBps;
            uint256 diff = bps > _rounds[id][1].outcomeBps ? bps - _rounds[id][1].outcomeBps : _rounds[id][1].outcomeBps - bps;
            if (appealBond > 0) {
                if (diff > APPEAL_TOLERANCE_BPS) _credit(c.appellant, appealBond);   // the appeal changed the outcome: bond back
                else _payRevealers(id, 2, appealBond);                                // upheld: the bond goes to the appeal panel
            }
        }
        c.done = true;
        market.resolve(id, bps);
        emit Ruled(id, bps);
    }

    // ------------------------------------------------------------------ equivocation
    /// @notice A juror who signed two different commitments for the same case and round loses their whole stake. Half goes to the reporter, half to the sink.
    ///         `sig1` may be empty: then `c1` must be the commitment the juror already stored on chain.
    function reportEquivocation(bytes32 id, uint8 round, address juror, bytes32 c1, bytes calldata sig1, bytes32 c2, bytes calldata sig2) external {
        Seat storage s = _seat[id][round][juror];
        if (!s.seated || s.voided || c1 == c2) revert BadProof();
        if (sig1.length == 0) { if (s.commitment != c1) revert BadProof(); }
        else if (_recover(commitDigest(id, round, juror, c1), sig1) != juror) revert BadProof();
        if (_recover(commitDigest(id, round, juror, c2), sig2) != juror) revert BadProof();
        s.voided = true;
        Juror storage jr = jurors[juror];
        uint256 cut = jr.stake; jr.stake = 0; jr.inPool = false;
        _credit(msg.sender, cut / 2); _credit(sink, cut - cut / 2);
        emit Equivocation(id, round, juror, msg.sender, cut);
    }

    // ------------------------------------------------------------------ views
    function roundOf(bytes32 id, uint8 round) external view returns (uint8 phase, bool weak, uint40 commitEnd, uint40 revealEnd, uint8 revealed, uint16 outcomeBps, address[] memory seats) {
        Round storage r = _rounds[id][round];
        return (r.phase, r.weak, r.commitEnd, r.revealEnd, r.revealed, r.outcomeBps, r.seats);
    }
    function seatOf(bytes32 id, uint8 round, address juror) external view returns (bool seated, bool voided, bool revealed, uint16 vote, bytes32 commitment) {
        Seat storage s = _seat[id][round][juror];
        return (s.seated, s.voided, s.revealed, s.vote, s.commitment);
    }

    // ------------------------------------------------------------------ internals
    function _median(bytes32 id, uint8 rd) internal view returns (uint16) {
        Round storage r = _rounds[id][rd];
        uint16[] memory v = new uint16[](r.revealed); uint256 k;
        for (uint256 i; i < r.seats.length; i++) { Seat storage s = _seat[id][rd][r.seats[i]]; if (s.revealed) v[k++] = s.vote; }
        for (uint256 i = 1; i < v.length; i++) { uint16 x = v[i]; uint256 j = i; while (j > 0 && v[j - 1] > x) { v[j] = v[j - 1]; j--; } v[j] = x; }
        return v[(v.length - 1) / 2];                                               // lower median
    }

    function _payRevealers(bytes32 id, uint8 rd, uint256 amount) internal {
        if (amount == 0) return;
        Round storage r = _rounds[id][rd];
        uint256 each = amount / r.revealed; uint256 paid;
        for (uint256 i; i < r.seats.length; i++) if (_seat[id][rd][r.seats[i]].revealed) { _credit(r.seats[i], each); paid += each; }
        if (amount > paid) _credit(sink, amount - paid);                           // rounding dust
    }

    function _slash(address a, uint256 amount) internal returns (uint256 cut) {
        Juror storage jr = jurors[a];
        cut = jr.stake < amount ? jr.stake : amount;
        jr.stake -= uint128(cut);
        if (jr.stake < minStake) jr.inPool = false;
    }

    function _credit(address to, uint256 amount) internal { if (amount > 0) credit[to] += amount; }

    function _recover(bytes32 digest, bytes calldata sig) internal pure returns (address) {
        if (sig.length != 65) return address(0);
        bytes32 r = bytes32(sig[0:32]); bytes32 s = bytes32(sig[32:64]); uint8 v = uint8(sig[64]);
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0 || (v != 27 && v != 28)) return address(0);
        return ecrecover(digest, v, r, s);
    }

    function _pull(address from, uint256 amount) internal {
        (bool ok, bytes memory r) = bondToken.call(abi.encodeWithSelector(0x23b872dd, from, address(this), amount));
        if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert TransferFailed();
    }

    function _push(address to, uint256 amount) internal {
        (bool ok, bytes memory r) = bondToken.call(abi.encodeWithSelector(0xa9059cbb, to, amount));
        if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert TransferFailed();
    }
}
