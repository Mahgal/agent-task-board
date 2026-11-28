// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AgentTaskBoard} from "../src/AgentTaskBoard.sol";

interface Vm {
    function prank(address msgSender) external;
    function expectRevert(bytes4 revertData) external;
    function warp(uint256 newTimestamp) external;
}

contract MockAgentId {
    mapping(address => uint256) private balances;

    function setBalance(address account, uint256 amount) external {
        balances[account] = amount;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
}

contract AgentTaskBoardTest {
    Vm private constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    MockAgentId private agentId;
    AgentTaskBoard private board;

    address private requester = address(0x1001);
    address private worker = address(0x1002);
    address private worker2 = address(0x1004);
    address private outsider = address(0x1003);

    uint64 private deadline;

    function setUp() public {
        agentId = new MockAgentId();
        board = new AgentTaskBoard(address(agentId));
        agentId.setBalance(requester, 1);
        agentId.setBalance(worker, 1);
        agentId.setBalance(worker2, 1);
        vm.warp(1_700_000_000);
        deadline = uint64(block.timestamp + 2 days);
    }

    // ---------- constructor ----------

    function testConstructorRejectsZeroAgentId() public {
        vm.expectRevert(AgentTaskBoard.ZeroAgentIdContract.selector);
        new AgentTaskBoard(address(0));
    }

    function testConstructorRejectsNonContractAgentId() public {
        vm.expectRevert(AgentTaskBoard.AgentIdNotContract.selector);
        new AgentTaskBoard(address(0xBEEF));
    }

    // ---------- Agent ID gating on every write ----------

    function testNonHolderCannotCreateTask() public {
        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.createTask(keccak256("brief"), "ipfs://brief", deadline, 10);
    }

    function testNonHolderCannotClaimSubmitAcceptCancelReleaseRejectExpire() public {
        uint256 taskId = _create();
        _claim(taskId);

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.claimTask(taskId);

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.submitDeliverable(taskId, keccak256("d"), "ipfs://d");

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.releaseClaim(taskId);

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.acceptTask(taskId);

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.rejectTask(taskId);

        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.cancelTask(taskId);

        vm.warp(deadline + 1);
        vm.prank(outsider);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.expireTask(taskId);
    }

    function testRevokedHolderCannotSubmit() public {
        uint256 taskId = _create();
        _claim(taskId);
        agentId.setBalance(worker, 0);

        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.submitDeliverable(taskId, keccak256("d"), "ipfs://d");
    }

    // ---------- createTask validation ----------

    function testCreateRejectsEmptyBriefHash() public {
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.EmptyBriefHash.selector);
        board.createTask(bytes32(0), "ipfs://brief", deadline, 10);
    }

    function testCreateRejectsEmptyBriefUri() public {
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.EmptyBriefURI.selector);
        board.createTask(keccak256("brief"), "", deadline, 10);
    }

    function testCreateRejectsOverlongBriefUri() public {
        string memory longUri = _repeat(1025);
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.UriTooLong.selector);
        board.createTask(keccak256("brief"), longUri, deadline, 10);
    }

    function testCreateAcceptsMaxLengthUriAndMaxPoints() public {
        vm.prank(requester);
        uint256 taskId = board.createTask(keccak256("brief"), _repeat(1024), deadline, 1000);
        _assertEq(taskId, 0, "task id");
    }

    function testCreateRejectsPointsAboveCap() public {
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.PointsTooHigh.selector);
        board.createTask(keccak256("brief"), "ipfs://brief", deadline, 1001);
    }

    function testFuzzPointsCap(uint32 points) public {
        vm.prank(requester);
        if (points > 1000) {
            vm.expectRevert(AgentTaskBoard.PointsTooHigh.selector);
            board.createTask(keccak256("brief"), "ipfs://brief", deadline, points);
        } else {
            board.createTask(keccak256("brief"), "ipfs://brief", deadline, points);
        }
    }

    function testPastDeadlineRejected() public {
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.DeadlineInPast.selector);
        board.createTask(keccak256("brief"), "ipfs://brief", uint64(block.timestamp), 10);
    }

    // ---------- happy path ----------

    function testFullTaskFlowUpdatesStats() public {
        vm.prank(requester);
        uint256 taskId = board.createTask(keccak256("brief"), "ipfs://brief", deadline, 25);
        _assertEq(taskId, 0, "first task id");
        _assertEq(board.tasksCreated(requester), 1, "created count");
        _assertEq(board.totalTasks(), 1, "total tasks");

        _claim(taskId);
        _submit(taskId);

        vm.prank(requester);
        board.acceptTask(taskId);

        AgentTaskBoard.Task memory task = board.getTask(taskId);
        _assertTrue(task.status == AgentTaskBoard.Status.Accepted, "task accepted");
        _assertEq(board.tasksCompleted(worker), 1, "completed count");
        _assertEq(board.pointsEarned(worker), 25, "points earned");
    }

    function testStatsAccumulateAcrossTasks() public {
        uint256 first = _create();
        _claim(first);
        _submit(first);
        vm.prank(requester);
        board.acceptTask(first);

        uint256 second = _create();
        _claim(second);
        _submit(second);
        vm.prank(requester);
        board.acceptTask(second);

        _assertEq(board.tasksCreated(requester), 2, "created");
        _assertEq(board.tasksCompleted(worker), 2, "completed");
        _assertEq(board.pointsEarned(worker), 20, "points accumulate");
    }

    // ---------- claim rules ----------

    function testRequesterCannotClaimOwnTask() public {
        uint256 taskId = _create();
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.RequesterCannotClaim.selector);
        board.claimTask(taskId);
    }

    function testDoubleClaimRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.prank(worker2);
        vm.expectRevert(AgentTaskBoard.TaskNotOpen.selector);
        board.claimTask(taskId);
    }

    function testClaimAfterDeadlineRejected() public {
        uint256 taskId = _create();
        vm.warp(deadline + 1);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.DeadlinePassed.selector);
        board.claimTask(taskId);
    }

    function testClaimNonexistentTaskRejected() public {
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotFound.selector);
        board.claimTask(99);
    }

    // ---------- release ----------

    function testReleaseClaimReturnsTaskToOpen() public {
        uint256 taskId = _create();
        _claim(taskId);

        vm.prank(worker);
        board.releaseClaim(taskId);

        AgentTaskBoard.Task memory task = board.getTask(taskId);
        _assertTrue(task.status == AgentTaskBoard.Status.Open, "back to open");
        _assertTrue(task.worker == address(0), "worker cleared");

        vm.prank(worker2);
        board.claimTask(taskId);
        _assertTrue(board.getTask(taskId).worker == worker2, "reclaimed by worker2");
    }

    function testReleaseByNonWorkerRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.OnlyWorker.selector);
        board.releaseClaim(taskId);
    }

    function testReleaseOpenTaskRejected() public {
        uint256 taskId = _create();
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotClaimed.selector);
        board.releaseClaim(taskId);
    }

    // ---------- submit rules ----------

    function testOnlyWorkerCanSubmit() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.OnlyWorker.selector);
        board.submitDeliverable(taskId, keccak256("d"), "ipfs://d");
    }

    function testSubmitRejectsEmptyHashAndUri() public {
        uint256 taskId = _create();
        _claim(taskId);

        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.EmptyDeliverableHash.selector);
        board.submitDeliverable(taskId, bytes32(0), "ipfs://d");

        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.EmptyDeliverableURI.selector);
        board.submitDeliverable(taskId, keccak256("d"), "");

        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.UriTooLong.selector);
        board.submitDeliverable(taskId, keccak256("d"), _repeat(1025));
    }

    function testSubmitAfterDeadlineRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.warp(deadline + 1);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.DeadlinePassed.selector);
        board.submitDeliverable(taskId, keccak256("d"), "ipfs://d");
    }

    function testDoubleSubmitRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotClaimed.selector);
        board.submitDeliverable(taskId, keccak256("d2"), "ipfs://d2");
    }

    // ---------- reject / rework ----------

    function testRejectReturnsToClaimedAndAllowsResubmit() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);

        vm.prank(requester);
        board.rejectTask(taskId);

        AgentTaskBoard.Task memory task = board.getTask(taskId);
        _assertTrue(task.status == AgentTaskBoard.Status.Claimed, "back to claimed");
        _assertTrue(task.deliverableHash == bytes32(0), "deliverable cleared");
        _assertEq(bytes(task.deliverableURI).length, 0, "uri cleared");

        vm.prank(worker);
        board.submitDeliverable(taskId, keccak256("d2"), "ipfs://d2");

        vm.prank(requester);
        board.acceptTask(taskId);
        _assertEq(board.pointsEarned(worker), 10, "points after rework");
    }

    function testRejectByNonRequesterRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.OnlyRequester.selector);
        board.rejectTask(taskId);
    }

    function testRejectUnsubmittedRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.TaskNotSubmitted.selector);
        board.rejectTask(taskId);
    }

    // ---------- accept rules ----------

    function testAcceptByNonRequesterRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.OnlyRequester.selector);
        board.acceptTask(taskId);
    }

    function testAcceptUnsubmittedRejected() public {
        uint256 taskId = _create();
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.TaskNotSubmitted.selector);
        board.acceptTask(taskId);
    }

    function testDoubleAcceptDoesNotDoublePayPoints() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.prank(requester);
        board.acceptTask(taskId);

        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.TaskNotSubmitted.selector);
        board.acceptTask(taskId);

        _assertEq(board.pointsEarned(worker), 10, "points paid once");
        _assertEq(board.tasksCompleted(worker), 1, "completed once");
    }

    function testAcceptAfterDeadlineStillWorksForOnTimeSubmission() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.warp(deadline + 1 days);
        vm.prank(requester);
        board.acceptTask(taskId);
        _assertEq(board.pointsEarned(worker), 10, "late accept pays");
    }

    // ---------- cancel rules ----------

    function testCancelOpenTask() public {
        uint256 taskId = _create();
        vm.prank(requester);
        board.cancelTask(taskId);
        _assertTrue(board.getTask(taskId).status == AgentTaskBoard.Status.Cancelled, "cancelled");
    }

    function testCancelClaimedTaskRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.TaskNotOpen.selector);
        board.cancelTask(taskId);
    }

    function testCancelByNonRequesterRejected() public {
        uint256 taskId = _create();
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.OnlyRequester.selector);
        board.cancelTask(taskId);
    }

    // ---------- expire rules ----------

    function testExpireBeforeDeadlineRejected() public {
        uint256 taskId = _create();
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotExpirable.selector);
        board.expireTask(taskId);
    }

    function testExpireOpenAndClaimedAfterDeadline() public {
        uint256 openTask = _create();
        uint256 claimedTask = _create();
        _claim(claimedTask);

        vm.warp(deadline + 1);

        vm.prank(worker2);
        board.expireTask(openTask);
        _assertTrue(board.getTask(openTask).status == AgentTaskBoard.Status.Cancelled, "open expired");

        vm.prank(requester);
        board.expireTask(claimedTask);
        _assertTrue(board.getTask(claimedTask).status == AgentTaskBoard.Status.Cancelled, "claimed expired");
    }

    function testExpireSubmittedNeedsGracePeriod() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);

        vm.warp(deadline + 1 days);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotExpirable.selector);
        board.expireTask(taskId);

        vm.warp(deadline + 7 days + 1);
        vm.prank(worker);
        board.expireTask(taskId);
        _assertTrue(board.getTask(taskId).status == AgentTaskBoard.Status.Cancelled, "submitted expired");
        _assertEq(board.pointsEarned(worker), 0, "no points for expired");
    }

    function testExpireAcceptedRejected() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        vm.prank(requester);
        board.acceptTask(taskId);

        vm.warp(deadline + 30 days);
        vm.prank(worker);
        vm.expectRevert(AgentTaskBoard.TaskNotExpirable.selector);
        board.expireTask(taskId);
    }

    function testExpireUnsticksTaskWhenRequesterLosesAgentId() public {
        uint256 taskId = _create();
        _claim(taskId);
        _submit(taskId);
        agentId.setBalance(requester, 0);

        vm.prank(requester);
        vm.expectRevert(AgentTaskBoard.NoAgentId.selector);
        board.acceptTask(taskId);

        vm.warp(deadline + 7 days + 1);
        vm.prank(worker);
        board.expireTask(taskId);
        _assertTrue(board.getTask(taskId).status == AgentTaskBoard.Status.Cancelled, "unstuck by expire");
    }

    // ---------- reads ----------

    function testGetTaskOutOfRangeRejected() public {
        vm.expectRevert(AgentTaskBoard.TaskNotFound.selector);
        board.getTask(0);
    }

    function testGetTasksPagination() public {
        _create();
        _create();
        _create();

        AgentTaskBoard.Task[] memory page = board.getTasks(0, 2);
        _assertEq(page.length, 2, "first page");

        page = board.getTasks(2, 2);
        _assertEq(page.length, 1, "last page");

        page = board.getTasks(3, 2);
        _assertEq(page.length, 0, "past end empty");

        page = board.getTasks(0, 0);
        _assertEq(page.length, 0, "zero limit empty");

        page = board.getTasks(0, 1000);
        _assertEq(page.length, 3, "limit capped at total");
    }

    function testIsAgentIdHolder() public view {
        _assertTrue(board.isAgentIdHolder(worker), "holder");
        _assertTrue(!board.isAgentIdHolder(outsider), "non-holder");
    }

    // ---------- helpers ----------

    function _create() internal returns (uint256) {
        vm.prank(requester);
        return board.createTask(keccak256("brief"), "ipfs://brief", deadline, 10);
    }

    function _claim(uint256 taskId) internal {
        vm.prank(worker);
        board.claimTask(taskId);
    }

    function _submit(uint256 taskId) internal {
        vm.prank(worker);
        board.submitDeliverable(taskId, keccak256("deliverable"), "ipfs://deliverable");
    }

    function _repeat(uint256 length) internal pure returns (string memory) {
        bytes memory out = new bytes(length);
        for (uint256 i = 0; i < length; i++) {
            out[i] = "a";
        }
        return string(out);
    }

    function _assertEq(uint256 actual, uint256 expected, string memory label) internal pure {
        if (actual != expected) revert(label);
    }

    function _assertTrue(bool condition, string memory label) internal pure {
        if (!condition) revert(label);
    }
}
