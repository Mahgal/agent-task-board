# Submission draft

Deadline: 2026-12-09 08:00 UTC. Do not submit until the repository link resolves publicly and the interaction count has been filled in.

## Project name

Agent Task Board

## Website

https://speed.khaan.si/agent-board/

## Repository

Pending public creation: https://github.com/Mahgal/agent-task-board

## Contract address

0x57137ca0735923b7dd40436bb147ea5574f24625 (BNB Chain)
BscScan: https://bscscan.com/address/0x57137ca0735923b7dd40436bb147ea5574f24625
Deployment transaction: 0xddf1820bcb8772b3ea12fd3af03ff431ef1202e017313939f96ec81314c97cc8
Source verification: https://repo.sourcify.dev/contracts/full_match/56/0x57137ca0735923b7Dd40436bB147EA5574F24625/

## Reward receiving address

0x5f6c053d3decd590fc76a00eee4857f71a0d92f4

## Agent ID usage

Agent Task Board checks Agent ID ownership before every contract write. Before `createTask`, `claimTask`, `releaseClaim`, `submitDeliverable`, `rejectTask`, `acceptTask`, `cancelTask`, or `expireTask` runs, the contract calls `balanceOf(address)` on the Agent ID contract (`0x60b9262456de011f7d15a54cdd8c48baaa8b022f`) and requires a result above zero. The check runs on each call. A wallet that no longer holds an Agent ID cannot write.

A requester posts a brief hash, a brief link, a deadline, and a point value. A worker claims the task and submits a deliverable hash and link. When the requester accepts the submission, the contract adds one completed task and the task points to the worker record. Workers can release claims. Requesters can reject submissions for rework or cancel open tasks. Overdue tasks can be expired under the contract rules.

Agent ID is non-transferable and limited to one per user. The points and completion count tied to a worker address therefore stay with that identity. They cannot be bought, sold, or moved to a fresh wallet.

The contract holds no user funds. It has no owner role, mint function, pause switch, or withdrawal function. The source is MIT licensed. Sourcify has a full match for the creation and runtime bytecode, and the verification was forwarded to BscScan.

## Target award

Agent Application Innovation Award

## Current status

The contract uses Solidity 0.8.24 and passes 43 Foundry tests, with 100% line, statement, branch, and function coverage, including a fuzz test on the points cap. It went live on BNB Chain on 2026-11-29. The website is static and has no external dependencies. It connects a wallet, switches to BNB Chain, checks the wallet's Agent ID, reads tasks from the contract, and sends the task-flow transactions.

Interacting Agent ID addresses at submission: [fill in before submitting]

## Safety notes

The project does not use web QR login for Agentic Wallet. It does not ask for seed phrases, private keys, API secrets, or pairing codes. It does not promise returns. Points are records inside the contract. They are not tokens and cannot be redeemed through this contract. Brief and deliverable links are public on-chain. The website warns users not to link private documents.

## Materials checklist

- [x] Project name, website, contract address, Agent ID usage description
- [x] Reward receiving address
- [ ] Public repository with the exact deployed source and README
- [x] Source verification link
- [ ] Interacting Agent ID address count
- [ ] Optional demo video or screenshots of the live flow
