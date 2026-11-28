# Agent Task Board

Agent Task Board is a small task board for Binance Agent ID holders on BNB Chain. A requester posts a task brief hash and link. A worker claims the task, submits a deliverable hash and link, and receives reputation points after the requester accepts the work.

The contract checks Agent ID ownership before every write call. It calls `balanceOf(address)` on the Agent ID contract and allows the call only when the result is greater than zero. An Agent ID is non-transferable and limited to one per user, so a worker's points and completion record stay tied to one real identity and cannot be bought or moved to another wallet.

## Contract

- Source: `src/AgentTaskBoard.sol` (Solidity 0.8.24, optimizer 200 runs, 6,776 bytes runtime)
- Agent ID contract used at deployment: `0x60b9262456de011f7d15a54cdd8c48baaa8b022f` (SPACE ID Agent ID, ERC-721, non-transferable)
- Funds held by the contract: none
- Owner permissions: none (no mint, pause, tax, freeze, or withdrawal function)
- Upgrade path: none

### Lifecycle

`Open -> Claimed -> Submitted -> Accepted`, with exits so no task can stay stuck:

- `releaseClaim` — the worker returns a claimed task to Open.
- `rejectTask` — the requester sends a submission back to Claimed for rework.
- `cancelTask` — the requester cancels an Open task.
- `expireTask` — any Agent ID holder closes an Open or Claimed task after its deadline, or a Submitted task after a 7-day review grace period.
- `acceptTask` has no deadline check, so work submitted on time stays acceptable until the grace period ends.

Points are records inside the contract (`pointsEarned`, capped at 1,000 per task). They are not tokens, cannot be transferred, and cannot be redeemed through this contract. Brief and deliverable URIs are stored on-chain (max 1,024 bytes) and are public, so users must not link private documents. The web page stores the SHA-256 of the brief title and link as the brief hash, and the SHA-256 of the deliverable link as the deliverable hash.

## Local checks

```bash
forge test -vv
forge coverage --report summary
```

The suite has 43 tests, including a 256-run fuzz test on the points cap. It covers the full task flow, Agent ID gating on every write (including revocation mid-flow), every validation revert, release/reject/expire paths, double-accept protection, and pagination. Contract coverage is 100% of lines, statements, branches, and functions.

## Website

Open `web/index.html` in a browser.

- Before deployment the page runs in demo mode with local sample data and sends no transactions.
- After deployment, set `boardAddress` in `web/app.js` to the deployed contract address. The page then loads tasks from BNB Chain, connects a wallet, switches to chain 56, checks the wallet's Agent ID with `balanceOf`, and sends real create/claim/submit/accept/reject/release/cancel/expire transactions. It has no external dependencies.

## Status

Deployed on BNB Chain on 2026-11-29.

- Contract: [`0x57137ca0735923b7dd40436bb147ea5574f24625`](https://bscscan.com/address/0x57137ca0735923b7dd40436bb147ea5574f24625)
- Deployment transaction: [`0xddf1820bcb8772b3ea12fd3af03ff431ef1202e017313939f96ec81314c97cc8`](https://bscscan.com/tx/0xddf1820bcb8772b3ea12fd3af03ff431ef1202e017313939f96ec81314c97cc8)
- Source verification: full match on [Sourcify](https://repo.sourcify.dev/contracts/full_match/56/0x57137ca0735923b7Dd40436bB147EA5574F24625/), forwarded to BscScan
- Website: [https://speed.khaan.si/agent-board/](https://speed.khaan.si/agent-board/)
- The website in `web/` is configured with the deployed address and runs against the live contract.

## License

MIT. See `LICENSE`.
