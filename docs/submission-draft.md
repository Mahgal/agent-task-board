# Submission draft

Fill every bracketed field before submitting. Deadline: 2026-12-09 08:00 UTC. Submit early; interactions only count during the submission period, so the contract must be live well before the deadline.

## Project name

Agent Task Board

## Website

[Add the public website URL after hosting.]

## Contract address

0x57137ca0735923b7dd40436bb147ea5574f24625 (BNB Chain)
BscScan: https://bscscan.com/address/0x57137ca0735923b7dd40436bb147ea5574f24625
Deployment transaction: 0xddf1820bcb8772b3ea12fd3af03ff431ef1202e017313939f96ec81314c97cc8

## Reward receiving address

0x06059c37e402b59d49c644d930bda1ffd1f06cf3 (the Binance Web3 wallet that deployed the contract; confirm before submitting)

## Agent ID usage

Agent Task Board uses Agent ID as the access rule and the identity layer for the full task flow. The contract calls `balanceOf(address)` on the Agent ID contract (`0x60b9262456de011f7d15a54cdd8c48baaa8b022f`) before a user can create a task, claim a task, release a claim, submit a deliverable, reject a submission, accept work, cancel a task, or expire an overdue task. No write path bypasses the check, and the check runs again on every call, so a wallet that stops holding an Agent ID loses write access immediately.

A requester posts a brief hash, a brief link, a deadline, and a point value. A worker claims the task and later submits a deliverable hash and link. The requester accepts the submission, and the contract records one completed task and the task points for the worker. A worker can release a claim, a requester can reject a submission for rework, and overdue tasks can be expired, so no task stays stuck when one side disappears.

Because an Agent ID is non-transferable and limited to one per user, the points and completion counts recorded for a worker address form a reputation record that cannot be bought, sold, or moved to a fresh wallet. That is the product's core use of Agent ID: task history and reputation are only meaningful when the identity behind them cannot be transferred or duplicated.

The contract does not hold user funds. It has no owner role, no mint function, no pause switch, and no withdrawal function. The source is open (MIT) and verified on BscScan.

## Target award

Agent Application Innovation Award

## Current status

The contract compiles with Solidity 0.8.24 and passes 43 Foundry tests (100% line, statement, branch, and function coverage), including a fuzz test on the points cap. It went live on BNB Chain on 2026-11-29 and its source is verified with a full match on Sourcify and BscScan. The website is a static page with no external dependencies: it connects a wallet, switches to BNB Chain, checks the wallet's Agent ID, reads tasks from the contract, and sends the full task flow as real transactions. [Add the number of interacting Agent ID addresses at submission time.]

## Safety notes

The project does not use web QR login for Agentic Wallet. It does not ask for seed phrases, private keys, API secrets, or pairing codes. It does not promise returns. Points are records inside the contract. They are not tokens and they cannot be redeemed through this contract. Brief and deliverable links are public on-chain, and the website tells users not to link private documents.

## Materials checklist

- [ ] Project name, website, contract address, Agent ID usage description (above)
- [ ] Reward receiving address
- [ ] Public repository with the exact deployed source and this README
- [ ] BscScan source verification link
- [ ] [Optional but useful: short demo video or screenshots of the live flow]
