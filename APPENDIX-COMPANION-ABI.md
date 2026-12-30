# Appendix: companion contract events, errors and functions

Reference list for the seven companion contracts in `reference/src/`. Signatures are copied from the Solidity source. Draft, unaudited, like the sources.

Source files read: `JuryArbiter.sol`, `PanelArbiter.sol`, `ValidationArbiter.sol`, `SplitWorker.sol`, `ChainlinkVrfSource.sol`, `Erc8183ReadAdapter.sol`, `JobStats.sol` (event/error/function definitions for `PanelVote` and `PanelAdvice` come from `ITokyoWork.sol`, interface `ITokyoWorkPanel`).

How to read the "Money" column: "yes" means the event or revert path involves tokens (or native token) moving or being credited. "no" means it only records state or blocks an action. "ledger" means a balance inside the contract changes but no token leaves the contract at that moment.

## Name collisions

Decode logs by (emitter address, topic0), never by event name alone. An error name alone is also not enough: two contracts can raise a same-named error with the same four-byte selector.

### Events with the same name

| Name | Where defined | Signature | Same topic0? |
|---|---|---|---|
| `Ruled` | JuryArbiter | `Ruled(bytes32 indexed id, uint16 workerBps)` | No. Different parameters, so a different topic0 from the one below. |
| `Ruled` | ValidationArbiter | `Ruled(bytes32 indexed id, address indexed validator, uint8 response)` | No. Note `workerBps` (0 to 10000) versus `response` (0 to 100). |
| `Credited` | core market (`ITokyoWork`) | `Credited(bytes32 indexed id, address indexed token, address indexed account, uint256 amount)` | Not defined in any companion. The jury uses `CreditAdded` (below), which has a different name and topic0. |
| `Withdrawn` | core market (`ITokyoWork`) | `Withdrawn(address indexed token, address indexed account, address to, uint256 amount)` | Not defined in any companion. Companions use `StakeWithdrawn`, `CreditWithdrawn`, `MemberPaid`. |

Ledger-style events across contracts that look alike but differ in name and shape:

| JuryArbiter | Core market | Difference |
|---|---|---|
| `CreditAdded(address indexed to, uint256 amount)` | `Credited(bytes32 indexed id, address indexed token, address indexed account, uint256 amount)` | Different name, no job id and no token in the jury version (the jury credits only its one bond token). |
| `CreditWithdrawn(address indexed from, address to, uint256 amount)` | `Withdrawn(address indexed token, address indexed account, address to, uint256 amount)` | Different name and parameters. |

### Custom errors raised by more than one contract (same name, same selector)

A selector is `bytes4(keccak256("Name()"))`; for these there are no parameters, so identical names mean identical selectors. The emitter address is the only thing that tells them apart.

| Error | Raised by | Meaning differs? |
|---|---|---|
| `WindowTooShort()` | JuryArbiter, ValidationArbiter | Yes. Jury: the job's remaining ruling window cannot fit the whole case. Validation: the job's `rulingWindow` is under 2 hours. |
| `NotAllJoined()` | SplitWorker | A team accept while a listed member has not joined. |
| `NotMember()` | PanelArbiter, SplitWorker | Yes. Panel: caller is not a panel member. Split: caller is not listed or has not joined (also raised when a rescue address lacks full approval). |
| `NotPoster()` | ValidationArbiter, core market | Same idea: caller is not the job's poster. |
| `BadStatus()` | ValidationArbiter, core market | Same idea: job is not in the status the call needs. |
| `TooEarly()` | JuryArbiter, core market | Same idea: called before the allowed time. |
| `TooLate()` | JuryArbiter, core market | Same idea: called after the allowed time. |
| `Reentrant()` | SplitWorker, core market | Same idea: a guarded function was re-entered. |
| `BadConfig()` | JuryArbiter, ChainlinkVrfSource, core market | Same name, same selector, different meaning: each rejects its own constructor input. Only the emitter tells them apart. |
| `BadOperator()` | `IAgentHandover` (agent-control registry), not a companion | Zero-address operator in `grantOperator`. Listed so readers do not confuse it with a companion error. |
| `NothingOwed()` / `NothingPending()` / `NothingToPay()` | core market / SplitWorker / JuryArbiter | Different names for the same situation (no balance to pay out). They do NOT share a selector. |
| `BadToken()`, `Insolvent()` | core market only | Not defined in any companion. The jury checks token movement by balance and raises `TransferFailed()` instead. |

Events that share a name inside one contract family only (no clash): `Bound` (ValidationArbiter), `Requested`, `Fulfilled`, `Ignored` (ChainlinkVrfSource), `Recorded` (JobStats), `Joined`, `Allocated`, `MemberPaid`, `RescueApproved` (SplitWorker).

---

## 1. JuryArbiter

Commit-reveal jury arbiter. Jurors may be accounts or contracts. Jurors who are the poster, worker, sink, case opener, or members of a team on either side are not drawn. Jurors bond a token, a panel is drawn with a random word, jurors commit then reveal a worker-share vote, the median rules, one appeal goes to a fresh larger panel. Calls `market.resolve(id, bps)` to apply the result.

### Events (16)

| Signature | When it fires | Money |
|---|---|---|
| `Bonded(address indexed juror, uint256 amount, uint256 stake)` | A juror bonds tokens (`bond`). `stake` is the new total. | yes: bond tokens pulled in |
| `UnstakeRequested(address indexed juror, uint64 unlockAt)` | A juror leaves the pool and starts the unstake delay. | no |
| `StakeWithdrawn(address indexed juror, uint256 amount)` | A juror takes their remaining stake out after the delay. | yes: tokens pushed out |
| `CaseOpened(bytes32 indexed id, address indexed opener)` | Someone opens a case for a disputed job naming this arbiter. | yes: the case fee is pulled from the opener (if the fee is above zero) |
| `DrawRequested(bytes32 indexed id, uint8 round, uint256 requestId, bool weak)` | A panel draw is requested: from the random source (`weak` false; `requestId` 0 if the source refused) or by the block-hash fallback (`weak` true, `requestId` 0). | no |
| `DrawPinned(bytes32 indexed id, uint8 round, address[] seats, bool weak)` | The panel is fixed and the commit window starts. | no |
| `DrawFailed(bytes32 indexed id, uint8 round)` | A draw could not be completed (late word or not enough eligible jurors); a new draw is allowed, and a new paid draw must wait the retry delay (5 minutes, doubling, at most 1 day). | no |
| `Committed(bytes32 indexed id, uint8 round, address indexed juror, bytes32 commitment)` | A seated juror's hidden vote is stored. | no |
| `Revealed(bytes32 indexed id, uint8 round, address indexed juror, uint16 workerBps)` | A seated juror reveals their vote (0 to 10000). | no |
| `Missed(bytes32 indexed id, uint8 round, address indexed juror, uint256 slashed)` | At round settlement, a seated juror who did not reveal. `slashed` is taken from stake into the case pot (0 if their seat was voided). | ledger: stake moves to the pot |
| `RoundSettled(bytes32 indexed id, uint8 round, bool decided, uint16 workerBps)` | A round ends. `decided` false means no ruling from that round (not enough reveals, or a stuck case closed); `workerBps` is 0 then. | ledger: pot shared among revealers, or sent to the sink if undecided |
| `Appealed(bytes32 indexed id, address indexed appellant)` | The poster, worker or a member of a team worker appeals once to a fresh panel. | yes: appeal bond pulled in (if above zero) |
| `Equivocation(bytes32 indexed id, uint8 round, address indexed juror, address indexed reporter, uint256 slashed)` | A juror is proven to have signed two different commitments; their whole stake is cut. | ledger: half credited to the reporter, half to the sink |
| `Ruled(bytes32 indexed id, uint16 workerBps)` | The result is applied to the market (`finalize`, or an appeal that could not be heard in `closeStuckCase`). | yes, indirectly: `market.resolve` pays out inside the market |
| `CreditAdded(address indexed to, uint256 amount)` | Any amount is added to someone's withdrawable balance (fees, slash shares, bond refunds). | ledger |
| `CreditWithdrawn(address indexed from, address to, uint256 amount)` | Someone withdraws their credit. `from` is the owner of the credit, `to` the receiver. | yes: tokens pushed out |

### Custom errors (23)

| Signature | When it reverts | Money |
|---|---|---|
| `BadConfig()` | Constructor only: market or bond token has no code, bad sink, stake or slash out of range, bad seat or quorum counts, a window under 10 minutes or over 7 days, a random source with no timeout, or the whole case longer than 30 days. | no |
| `BadAmount()` | Bond of zero, bond while an unstake is pending, bond over the size limit, or `requestUnstake` with no stake or one already pending. | no |
| `StillLocked()` | Withdrawing stake before the unlock time, without a requested unstake, or while seats are still open. | no |
| `NotOpenable()` | Case not openable: job is not Disputed or does not name this arbiter. | no |
| `WindowTooShort()` | The job's remaining ruling window is too short for the case, a draw, or an appeal. | no |
| `AlreadyOpen()` | `openCase` on a case already open. | no |
| `NotOpen()` | Case not open, already done, or the job is no longer Disputed. | no |
| `BadPhase()` | Action does not fit the current round phase (draw, commit, reveal, settle, appeal). | no |
| `TooEarly()` | Weak draw before the random source's timeout; a paid draw before the retry wait after a failed paid draw has passed; pinning before the block delay; revealing during commits; settling or finalizing before the window closes. | no |
| `TooLate()` | Commit, reveal or appeal after the window; pinning after the hash expired. | no |
| `NoSource()` | `startDraw` when no random source is configured. | no |
| `OnlySource()` | `fulfillRandomness` called by anyone but the configured random source. | no |
| `NotSeated()` | Commit or reveal by someone not on the panel, voided, or with nothing committed. | no |
| `AlreadyCommitted()` | Second commit, or an all-zero commitment. | no |
| `StakeTooLow()` | Commit or reveal by a juror whose stake is zero or below the missed-reveal slash. | no |
| `PoolTooSmall()` | A draw when the pool is smaller than the panel; an appeal when the pool cannot field both panels. | no |
| `NotStuck()` | `closeStuckCase` on a case that can still draw, or whose job is no longer Disputed. | no |
| `BadReveal()` | Vote over 10000 or the reveal does not match the commitment. | no |
| `NotParty()` | Appeal by someone who is not the poster, the worker or a team-worker member. | no |
| `NothingToPay()` | `withdrawCredit` with a zero balance. | no |
| `BadProof()` | Bad or missing signature in `commitFor` (a plain-key signature, or an ERC-1271 answer from a contract juror), or an invalid equivocation report (same commitments, self-report, voided or unseated juror, old stake period). | no |
| `TransferFailed()` | Token call failed, or the contract's balance did not change by exactly the amount (fee-on-transfer or lying token). | no: the whole call is undone |
| `NoOutcome()` | `finalize` before the round has a ruling. | no |

### Functions

Views (37):

| Signature | What it does |
|---|---|
| `market() returns (ITokyoWork)` | The market this arbiter serves (fixed at deployment). |
| `bondToken() returns (address)` | The single token used for bonds, fees and credit. |
| `randomSource() returns (address)` | The random source address; zero means only the weak fallback draw exists. |
| `sink() returns (address)` | Receiver of slash shares that are not paid to jurors. |
| `minStake() returns (uint256)` | Smallest stake that puts a juror in the pool. |
| `missedSlash() returns (uint256)` | Amount cut from a seated juror who does not reveal. |
| `caseFee() returns (uint256)` | Fee the opener pays, shared by revealing round-1 jurors. |
| `appealBond() returns (uint256)` | Bond the appellant pays. |
| `seats1() returns (uint8)` | Round-1 panel size. |
| `quorum1() returns (uint8)` | Reveals needed in round 1. |
| `seats2() returns (uint8)` | Appeal panel size. |
| `quorum2() returns (uint8)` | Reveals needed in the appeal. |
| `commitWindow() returns (uint40)` | Seconds jurors have to commit. |
| `revealWindow() returns (uint40)` | Seconds jurors have to reveal. |
| `appealWindow() returns (uint40)` | Seconds allowed to appeal after round 1. |
| `randomTimeout() returns (uint40)` | Seconds to wait for the random source before the weak fallback opens. |
| `weakWindow() returns (uint40)` | Seconds allowed for the two-step weak draw. |
| `APPEAL_TOLERANCE_BPS() returns (uint16)` | 500: appeal medians this far apart count as a changed outcome. |
| `UNSTAKE_DELAY() returns (uint256)` | 45 days between requesting unstake and withdrawing. |
| `WEAK_DELAY() returns (uint256)` | 5 blocks between a weak-draw request and the block hash used. |
| `WEAK_EXPIRY() returns (uint256)` | 200 blocks the hash stays usable after that. |
| `PIN_GAS_RESERVE() returns (uint256)` | 250,000: the panel search stops when this much gas is left. |
| `RETRY_BASE() returns (uint256)` | 5 minutes: wait after the first failed paid draw; doubles each time. |
| `RETRY_CAP() returns (uint256)` | 1 day: longest retry wait. |
| `activeBlock(address) returns (uint64)` | Block at which a juror last entered the pool. |
| `jurors(address) returns (uint128 stake, uint64 unlockAt, bool inPool)` | A juror's stake record. |
| `pool(uint256) returns (address)` | Pool entry by index. |
| `credit(address) returns (uint256)` | Withdrawable credit balance. |
| `cases(bytes32) returns (bool open, bool appealed, bool done, uint8 round, uint40 appealEnd, address appellant, uint256 pot)` | Case record. |
| `seatsHeld(address) returns (uint32)` | Open seats a juror holds. |
| `jurorEpoch(address) returns (uint32)` | Count of completed exits (limits how old an equivocation can be punished). |
| `poolLength() returns (uint256)` | Number of active jurors in the pool. |
| `commitmentOf(bytes32 id, uint8 round, address juror, uint16 workerBps, bytes32 salt) returns (bytes32)` | The commitment a juror should store for a vote and salt. |
| `commitDigest(bytes32 id, uint8 round, address juror, bytes32 commitment) returns (bytes32)` | The typed-data digest a juror signs for `commitFor` and equivocation proofs (plain key or ERC-1271 contract signature). |
| `roundOf(bytes32 id, uint8 round) returns (uint8 phase, bool weak, uint40 commitEnd, uint40 revealEnd, uint8 revealed, uint16 outcomeBps, address[] seats)` | A round's state and panel. |
| `seatOf(bytes32 id, uint8 round, address juror) returns (bool seated, bool voided, bool revealed, uint16 vote, bytes32 commitment)` | One juror's seat in a round. |

State-changing (18):

| Signature | What it does |
|---|---|
| `bond(uint256 amount)` | Bond tokens; enters the pool at or above `minStake`. Moves money in. |
| `requestUnstake()` | Leave the pool and start the 45-day delay. |
| `withdrawStake()` | Take the stake out to yourself after the delay. Moves money out. |
| `withdrawStakeTo(address to)` | Same, paid to any address. Moves money out. |
| `withdrawCredit(address to)` | Withdraw your credit balance to `to`. Moves money out. |
| `openCase(bytes32 id)` | Open a case for a Disputed job; pays the case fee. Moves money in. |
| `startDraw(bytes32 id)` | Ask the random source for a word (once per round, again after a failed draw and its retry wait). A newer request replaces the older one. |
| `fulfillRandomness(uint256 requestId, uint256 word)` | Callback from the random source only; pins the panel. Stale calls are ignored, not reverted. |
| `startWeakDraw(bytes32 id)` | Weaker fallback step 1: block-hash draw request. |
| `pinWeakDraw(bytes32 id)` | Weaker fallback step 2: pin the panel from the block hash. |
| `commit(bytes32 id, bytes32 commitment)` | Seated juror stores a hidden vote. |
| `commitFor(bytes32 id, address juror, bytes32 commitment, bytes sig)` | Anyone submits a juror's signed commitment for them; the signature may be a plain-key signature or an ERC-1271 answer. |
| `reveal(bytes32 id, uint16 workerBps, bytes32 salt)` | Seated juror opens the vote. |
| `settleRound(bytes32 id)` | Close a round: slash non-revealers, take the median, pay or credit the pot. |
| `appeal(bytes32 id)` | Appeal once to a fresh panel; pays the appeal bond. Moves money in. |
| `finalize(bytes32 id)` | Apply the ruling by calling `market.resolve`. Moves money (inside the market). |
| `closeStuckCase(bytes32 id)` | Close a case whose next panel can no longer fit (a weak draw in progress counts as stuck only when less time is left than a commit plus a reveal window); refunds the opener or appellant; may resolve with the round-1 result. |
| `reportEquivocation(bytes32 id, uint8 round, address juror, bytes32 c1, bytes sig1, bytes32 c2, bytes sig2)` | Prove a juror signed two commitments; cuts their whole stake. |

Also: `constructor(ITokyoWork market_, Config c)`. Extra interface in the file: `IRandomnessSource.requestRandomness(uint256 salt) returns (uint256 requestId)`.

---

## 2. PanelArbiter

Binding panel: a fixed member set votes on a disputed job; when `threshold` members agree, it calls `market.resolve` with 10000 (worker wins) or 0 (poster wins). Implements `ITokyoWorkPanel`.

### Events (2, defined in `ITokyoWorkPanel`)

| Signature | When it fires | Money |
|---|---|---|
| `PanelVote(bytes32 indexed id, address indexed member, bool workerWins)` | A member casts a vote. | no |
| `PanelAdvice(bytes32 indexed id, uint16 workerBps, bytes32 ref)` | The threshold is reached; fired just before `market.resolve`. `ref` is always zero here. | yes, indirectly: the market pays out on `resolve` |

### Custom errors (6)

| Signature | When it reverts | Money |
|---|---|---|
| `NotMember()` | Caller is not a panel member. | no |
| `AlreadyVoted()` | The member already voted on this job. | no |
| `NotMyDispute()` | The job does not name this panel as arbiter; or the caller is the poster or worker; or the caller is a member of a team on either side. | no |
| `Closed()` | The job is not Disputed, or the ruling window has ended (a late vote could never count). | no |
| `BadThreshold()` | Constructor only: threshold is not strictly more than half the members, or exceeds the member count. | no |
| `BadMembers()` | Constructor only: duplicate member, zero address, or the member is the market or the panel itself. | no |

### Functions

Views (7):

| Signature | What it does |
|---|---|
| `market() returns (ITokyoWork)` | The market served. |
| `members() returns (address[])` | Everyone on the panel, in deployment order. |
| `threshold() returns (uint256)` | Matching votes needed to resolve. |
| `isMember(address) returns (bool)` | Whether an address is a panel member. |
| `voted(bytes32, address) returns (bool)` | Whether that member voted on that job. |
| `yes(bytes32) returns (uint256)` | Worker-wins votes for a job. |
| `no(bytes32) returns (uint256)` | Poster-wins votes for a job. |

State-changing (1):

| Signature | What it does |
|---|---|
| `vote(bytes32 id, bool workerWins)` | Cast a vote; the vote that reaches the threshold resolves the job. Moves money (inside the market). |

Also: `constructor(ITokyoWork market_, address[] members, uint256 threshold_)`.
---

## 3. ValidationArbiter

Arbiter that rules a disputed job by an on-chain validation result for the job's receipt hash. No human vote.

### Events (3)

| Signature | When it fires | Money |
|---|---|---|
| `Bound(bytes32 indexed id, address indexed validator)` | The poster names the validator for an Open job. | no |
| `SaltPinned(bytes32 indexed id, bytes32 salt)` | The poster or worker pins the one salt that counts for a job whose plain receipt slot was taken by someone else. | no |
| `Ruled(bytes32 indexed id, address indexed validator, uint8 response)` | The validator's result is applied; the market is resolved with `response * 100` basis points. | yes, indirectly: the market pays out on `resolve` |

### Custom errors (17)

| Signature | When it reverts | Money |
|---|---|---|
| `NotPoster()` | `bind` called by someone other than the job's poster. | no |
| `NotMine()` | The job does not name this contract as arbiter. | no |
| `BadStatus()` | `bind` when the job is not Open; `rule` or `pinSalt` when it is not Disputed. | no |
| `AlreadyBound()` | A validator is already bound to this job. | no |
| `NotBound()` | `rule` or `pinSalt` on a job with no bound validator. | no |
| `ConflictedValidator()` | Validator is the poster (at bind), or at rule is the worker or the owner or wallet of the worker's agent id. | no |
| `BadValidator()` | Validator is the zero address, this arbiter, the market, or the registry. | no |
| `WindowTooShort()` | The job's `rulingWindow` is under 2 hours (finality delay plus one hour). | no |
| `NoResult()` | The registry has no matching, final response yet (no response hash, wrong validator, wrong agent id, still inside the finality delay, or the answer predates the delivery). | no |
| `BadResponse()` | Response above 100. | no |
| `LapseTooLow()` | The job's `rulingLapseBps` is below 5000, so a silent validator would favour the poster too much. | no |
| `NotParty()` | `pinSalt` called by someone other than the job's poster or worker. | no |
| `AlreadyPinned()` | `pinSalt` on a job whose pinned salt still has a usable request. | no |
| `NotPinned()` | `ruleSalted` on a job with no pinned salt. | no |
| `WrongSalt()` | `ruleSalted` with a salt other than the pinned one. | no |
| `SaltAlreadyPinned()` | `rule` (the plain request) on a job that has a pinned salt: only the pinned request counts. | no |
| `NotBlocked()` | `pinSalt` when the plain receipt slot is free, or is the bound validator's own request that can still rule for this job (right agent id, not answered before delivery, including a pending one): no salt is needed. | no |

### Functions

Views (7):

| Signature | What it does |
|---|---|
| `market() returns (ITokyoWork)` | The market served. |
| `registry() returns (IValidationRegistry)` | The validation registry read. |
| `validatorOf(bytes32) returns (address)` | Validator bound to a job. |
| `pinned(bytes32) returns (bool)` | A salt has been pinned for the job. |
| `saltOf(bytes32) returns (bytes32)` | The one salt that counts, once pinned. |
| `FINALITY_DELAY() returns (uint256)` | 1 hour a result must stand before it can be used. |
| `MIN_LAPSE_BPS() returns (uint16)` | 5000: minimum worker share on a silent-validator lapse. |

State-changing (4):

| Signature | What it does |
|---|---|
| `bind(bytes32 id, address validator)` | Poster binds one validator while the job is Open. |
| `rule(bytes32 id)` | Anyone applies the validator's result for the plain request (`receiptOf(id)`). Reverts `SaltAlreadyPinned` once a salt is pinned. |
| `pinSalt(bytes32 id, bytes32 salt)` | Poster or worker, only while Disputed and only when the plain receipt slot cannot rule for this job (held by someone else, or by the bound validator under another agent id, or answered before delivery). From then on only the request under that salt counts. A pinned salt may be replaced once if its own slot is unusable in the same way. |
| `ruleSalted(bytes32 id, bytes32 salt)` | Anyone applies the validator's result for the pinned salt. |
| `rule(bytes32 id)` | Anyone applies the validator's final result. Moves money (inside the market). |

Also: `constructor(ITokyoWork market_, IValidationRegistry registry_)`. `rule` also reads the market's `identityRegistry()` (through `ITokyoWorkReputation`) to check the validator is not the worker's own agent. Extra interface in the file: `IValidationRegistry.getValidationStatus(bytes32 requestHash) returns (address validatorAddress, uint256 agentId, uint8 response, bytes32 responseHash, string tag, uint256 lastUpdate)` (view).

---

## 4. SplitWorker

A team contract that works a job as one worker and splits earnings by fixed shares (basis points, total 10000). Members must call `join` before they count as members. No `receive` function: it holds tokens the market pays it.

### Events (4)

| Signature | When it fires | Money |
|---|---|---|
| `Allocated(address indexed token, uint256 amount)` | `distribute` assigns new balance to members by share. | ledger: no token leaves |
| `MemberPaid(address indexed token, address indexed member, address to, uint256 amount)` | A member withdraws their part to `to`. | yes: tokens out |
| `Joined(address indexed member)` | A listed person accepts membership. | no |
| `RescueApproved(address indexed target, address indexed member)` | A member approves an alternate address for claiming market credit. | no |

### Custom errors (6)

| Signature | When it reverts | Money |
|---|---|---|
| `NotAllJoined()` | `accept`, `acceptAt` or `acceptWithAdmission` while a listed member has not called `join`. | no |
| `NotMember()` | Caller is not listed or has not joined; also `claimCredit(token, to)` to an address not approved by all members. | no |
| `BadShares()` | Constructor input invalid (empty, mismatched, over 32 members, zero address, duplicate, zero share, or total not 10000). | no |
| `NothingPending()` | `distribute` with nothing new to assign, or `withdraw` with nothing owed. | no |
| `Failed()` | A token transfer, approval or balance read failed, or the balance changed by a different amount than asked (bond pull or withdrawal). | no: the call is undone |
| `Reentrant()` | A guarded function was re-entered. | no |

### Functions

Views (9):

| Signature | What it does |
|---|---|
| `market() returns (ITokyoWork)` | The only market this team works in. |
| `members(uint256) returns (address)` | Member address by index. |
| `shares(uint256) returns (uint16)` | Share in basis points by index. |
| `isMember(address) returns (bool)` | True after the listed person joined. |
| `isListed(address) returns (bool)` | Named at deployment. |
| `joinedCount() returns (uint256)` | Number of listed members who have called `join`. |
| `rescueVotes(address) returns (uint256)` | Number of members who approved a rescue address. |
| `pending(address member, address token) returns (uint256)` | Amount a member can withdraw. |
| `accounted(address token) returns (uint256)` | Amount already assigned to members. |

State-changing (12; `claimCredit` has two forms):

| Signature | What it does |
|---|---|
| `join()` | A listed person accepts membership. |
| `accept(bytes32 id, uint256 agentId)` | A member accepts a job as the team; the bond is pulled from the caller and checked by balance change. Moves money in. |
| `acceptAt(bytes32 id, uint256 agentId, uint256 minReward)` | As `accept`, but reverts if the job's reward is below `minReward`. Moves money in. |
| `acceptWithAdmission(bytes32 id, uint256 agentId, uint64 voucherDeadline, bytes signature)` | As `accept`, for a job that names an admitter; the voucher must be for this contract as worker. Moves money in. |
| `annotate(bytes32 id, uint8 kind, string uri)` | A member points at content behind a delivery (log only). |
| `deliver(bytes32 id, bytes32 deliverable)` | A member submits the work to the market. |
| `dispute(bytes32 id)` | A member disputes a rejection. |
| `claimCredit(address token, address to)` | Pull market credit to the team, or to an address every member approved. Moves money. |
| `claimCredit(address token)` | Pull market credit to the team. Moves money. |
| `approveRescue(address target)` | A member approves an alternate receiving address. |
| `distribute(address token)` | Anyone: assign unassigned balance to members by share. |
| `withdraw(address token, address to)` | A member takes their assigned part. Moves money out. |

Also: `constructor(ITokyoWork market_, address[] members_, uint16[] shares_)`. `acceptWithAdmission` is reached through `ITokyoWorkAdmission`. Helper interface in the file: `IERC20Min` (`transfer`, `approve`, `balanceOf`).

---

## 5. ChainlinkVrfSource

Random source for one JuryArbiter: requests one random word from a Chainlink VRF v2.5 wrapper, paying in the chain's native token, and hands it to the jury. Does not check the proof itself; trusts only the wrapper address.

### Events (3)

| Signature | When it fires | Money |
|---|---|---|
| `Requested(uint256 indexed requestId, uint256 salt, uint256 paid)` | A request is sent to the wrapper. `paid` is the native-token price. | yes: native token paid to the wrapper |
| `Fulfilled(uint256 indexed requestId)` | The wrapper delivered a word and the jury accepted the call. | no |
| `Ignored(uint256 indexed requestId)` | The wrapper delivered a word but the jury call reverted; the callback itself still succeeds. | no |

### Custom errors (5)

| Signature | When it reverts | Money |
|---|---|---|
| `OnlyJury()` | `requestRandomness` by anyone but the bound jury. | no |
| `OnlyWrapper()` | `rawFulfillRandomWords` by anyone but the wrapper. | no |
| `Underfunded(uint256 need, uint256 have)` | Balance below the wrapper's current price. | no |
| `BadConfig()` | Constructor only: wrapper has no code, zero jury, gas limit under 1,000,000, confirmations under 3 or over 200, or zero `maxPrice`. | no |
| `PriceTooHigh(uint256 price, uint256 max)` | The wrapper's current price is above `maxPrice`; the request is refused (the jury waits for its fallback). | no |

### Functions

Views (6):

| Signature | What it does |
|---|---|
| `wrapper() returns (IVRFV2PlusWrapper)` | The wrapper used. |
| `jury() returns (address)` | The one jury this source serves. |
| `callbackGasLimit() returns (uint32)` | Gas limit for the callback (at least 1,000,000). |
| `confirmations() returns (uint16)` | Block confirmations requested (at least 3). |
| `maxPrice() returns (uint256)` | Most one request may cost, in native token. |
| `price() returns (uint256)` | Current native-token price of one request. |

State-changing (3):

| Signature | What it does |
|---|---|
| `receive()` (payable) | Accepts native token to fund requests. Moves money in. |
| `requestRandomness(uint256 salt) returns (uint256 requestId)` | Jury only: pay the wrapper and request one word. Moves money out. |
| `rawFulfillRandomWords(uint256 requestId, uint256[] randomWords)` | Wrapper only: forward the first word to the jury. |

Also: `constructor(IVRFV2PlusWrapper wrapper_, address jury_, uint32 callbackGasLimit_, uint16 confirmations_, uint256 maxPrice_)`. Helper interfaces in the file: `IVRFV2PlusWrapper` (`requestRandomWordsInNative`, `calculateRequestPriceNative`), `IFulfillRandomness` (`fulfillRandomness`).

---

## 6. Erc8183ReadAdapter

Read-only adapter: shows a Tokyo Work job in the ERC-8183 `getJob(uint256)` shape. No write functions, no funds, no events. The numeric `jobId` is the job's index in the market's append-only list.

### Events (0)

None.

### Custom errors (1)

| Signature | When it reverts | Money |
|---|---|---|
| `InvalidJob()` | `getJob` with an index at or beyond the market's job count; `statusOf` for status `None`. | no |

### Types

`enum JobStatus { Open, Funded, Submitted, Completed, Rejected, Expired }`

`struct Job { uint256 id; address client; address provider; address evaluator; string description; uint256 budget; uint256 expiredAt; JobStatus status; address hook; }`

### Functions

Views (3):

| Signature | What it does |
|---|---|
| `market() returns (ITokyoWork)` | The market read. |
| `getJob(uint256 jobId) returns (Job j)` | The job in the 8183 shape (poster as client and evaluator, worker as provider, reward as budget, deadline as expiry). |
| `statusOf(ITokyoWork.Status s) returns (JobStatus)` | Maps a Tokyo Work status to the 8183 status (pure). |

State-changing (0): none.

Also: `constructor(ITokyoWork market_)`.

---

## 7. JobStats

Permissionless per-worker counters read from finished jobs of any market. Counts each (market, job) once. Holds no funds.

### Events (1)

| Signature | When it fires | Money |
|---|---|---|
| `Recorded(address indexed market, bytes32 indexed id, address indexed worker, ITokyoWork.Status status)` | A finished job is counted. `status` is Paid, Rejected or Refunded. | no (only counts what the market already paid) |

### Custom errors (3)

| Signature | When it reverts | Money |
|---|---|---|
| `NotFinished()` | The job is not Paid, Rejected or Refunded. | no |
| `AlreadyRecorded()` | That (market, job) was already counted. | no |
| `NoWorker()` | The job has no worker. | no |

### Types

`struct Stats { uint32 paid; uint32 silence; uint32 split; uint32 rejected; uint32 refunded; uint32 counterparties; }`

### Functions

Views (3):

| Signature | What it does |
|---|---|
| `recorded(address market, bytes32 id) returns (bool)` | Whether the job was already counted. |
| `statsOf(address market, address worker) returns (Stats)` | The worker's counters in that market. |
| `paidVolume(address market, address worker, address token) returns (uint256)` | Sum of reward paid to the worker in that token (bond excluded). |

State-changing (1):

| Signature | What it does |
|---|---|
| `record(ITokyoWork market, bytes32 id)` | Anyone counts a finished job. Moves no money. |

---

## Counts

| Contract | Events | Errors | Views | State-changing |
|---|---|---|---|---|
| JuryArbiter | 16 | 23 | 37 | 18 |
| PanelArbiter | 2 | 6 | 7 | 1 |
| ValidationArbiter | 3 | 17 | 7 | 4 |
| SplitWorker | 4 | 5 | 8 | 12 |
| ChainlinkVrfSource | 3 | 5 | 6 | 3 (incl. `receive`) |
| Erc8183ReadAdapter | 0 | 1 | 3 | 0 |
| JobStats | 1 | 3 | 3 | 1 |
