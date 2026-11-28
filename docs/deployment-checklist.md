# Deployment checklist

Stop before any broadcast step until the project owner confirms the wallet, the network, and the gas budget.

Timeline pressure: the submission period ends 2026-12-09 08:00 UTC, and only interactions during the submission period count toward the Innovation Award's 30-address threshold. Deploy as early as possible (target: within 24–48 hours), then spend the remaining days on real usage, and submit the form before the deadline.

## Owner steps

1. Open the Binance app and confirm the account can use Binance Wallet and Agentic Wallet.
2. Claim one Agent ID in the Binance app if the account does not have one (Wallet → homepage banner → Agent ID).
3. Add enough BNB for deployment and test transactions. The contract runtime is 6,776 bytes, so deployment is a small transaction; keep a margin for the smoke tests below.
4. Choose a BNB Chain RPC endpoint that the owner trusts.
5. Deploy `AgentTaskBoard` with the Agent ID contract address as the constructor argument.
6. Verify the source code on BscScan (command below).
7. Publish the repository with the same source code used for deployment.
8. Set `boardAddress` in `web/app.js` to the deployed address, host the static website, and confirm the page loads live tasks.
9. Run the smoke tests below with the owner's Agent ID wallet.
10. Seed real tasks and invite real Agent ID holders (plan below) until at least 30 Agent ID addresses have interacted.
11. Submit the project name, website, contract address, Agent ID usage description, and reward receiving address before 2026-12-09 08:00 UTC.

## Deploy command shape

Use an encrypted keystore or a hardware wallet. Do not paste a private key into chat, a shell history file, or a project file.

```bash
forge create src/AgentTaskBoard.sol:AgentTaskBoard \
  --rpc-url "$BSC_RPC_URL" \
  --account "$DEPLOYER_ACCOUNT" \
  --broadcast \
  --constructor-args 0x60b9262456de011f7d15a54cdd8c48baaa8b022f
```

## BscScan verification

Use the same compiler version and optimizer settings as `foundry.toml` (Solidity 0.8.24, optimizer on, 200 runs). With a BscScan API key in the environment:

```bash
forge verify-contract "$BOARD_ADDRESS" src/AgentTaskBoard.sol:AgentTaskBoard \
  --chain-id 56 \
  --constructor-args $(cast abi-encode "constructor(address)" 0x60b9262456de011f7d15a54cdd8c48baaa8b022f) \
  --etherscan-api-key "$BSCSCAN_API_KEY" \
  --watch
```

Confirm the BscScan page shows the verified source and that `agentId()` returns `0x60b9262456de011f7d15a54cdd8c48baaa8b022f`.

## Smoke tests after deployment

From the website, with the owner's Agent ID wallet:

1. Connect: the page switches to BNB Chain and shows "Agent ID: held".
2. Create a task; confirm it appears in the list and on BscScan.
3. From a second Agent ID wallet (a real second user, not an extra account of the owner): claim, submit a deliverable.
4. Accept from the requester wallet; confirm `pointsEarned` and `tasksCompleted` update.
5. Exercise one reject-and-resubmit and one release-claim so the full lifecycle is proven live.
6. Confirm a wallet without an Agent ID is rejected by the contract (a read-only `eth_call` simulation is enough; do not waste gas on a doomed transaction).

## Reaching 30 real interactions

The Innovation Award needs at least 30 Agent ID addresses to interact with the submitted contract during the submission period. Invite real Agent ID holders to use the board for real tasks. Do not create extra accounts, script fake activity, or pay for empty interactions; Binance can disqualify projects for volume manipulation.

Honest ways to earn real interactions:

- Seed the board with real, useful micro-tasks (summaries, translations, reviews, checks) with clear briefs, and actually accept good work so early workers build a visible record.
- Post the launch on Binance Square and X with the campaign hashtags `#BinanceWalletHackathon` and `#AgenticWallet`, explaining what the board does and linking the live site.
- Ask community members who already hold an Agent ID to post one real task each; every poster, claimer, and submitter counts as an interacting address.
- Track the count from BscScan (unique `from` addresses on contract transactions that hold an Agent ID) and keep inviting until the count is comfortably above 30 before submitting.
