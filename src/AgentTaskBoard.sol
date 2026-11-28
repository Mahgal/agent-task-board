// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IAgentId {
    function balanceOf(address owner) external view returns (uint256);
}

/// @title AgentTaskBoard
/// @notice A task board where every write action requires a Binance Agent ID.
/// @dev The contract holds no funds and grants no owner permissions. Points are
/// non-transferable reputation records keyed to the worker address; because an
/// Agent ID is non-transferable and limited to one per user, a worker's record
/// cannot be bought or moved to another identity.
/// Lifecycle: Open -> Claimed -> Submitted -> Accepted. A worker may release a
/// claim back to Open, a requester may reject a submission back to Claimed for
/// rework, and tasks that pass their deadline can be expired so no task is
/// stuck forever (submitted tasks get a review grace period first).
contract AgentTaskBoard {
    enum Status {
        Open,
        Claimed,
        Submitted,
        Accepted,
        Cancelled
    }

    struct Task {
        address requester;
        address worker;
        bytes32 briefHash;
        string briefURI;
        bytes32 deliverableHash;
        string deliverableURI;
        uint64 deadline;
        uint32 points;
        Status status;
    }

    /// @notice Maximum byte length for brief and deliverable URIs stored on-chain.
    uint256 public constant MAX_URI_LENGTH = 1024;
    /// @notice Maximum page size returned by getTasks.
    uint256 public constant MAX_PAGE_SIZE = 50;
    /// @notice Extra time a submitted task stays acceptable after its deadline
    /// before anyone may expire it.
    uint64 public constant REVIEW_GRACE = 7 days;

    IAgentId public immutable agentId;
    Task[] private tasks;

    mapping(address => uint256) public tasksCreated;
    mapping(address => uint256) public tasksCompleted;
    mapping(address => uint256) public pointsEarned;

    event TaskCreated(
        uint256 indexed taskId, address indexed requester, bytes32 briefHash, uint64 deadline, uint32 points
    );
    event TaskClaimed(uint256 indexed taskId, address indexed worker);
    event ClaimReleased(uint256 indexed taskId, address indexed worker);
    event DeliverableSubmitted(uint256 indexed taskId, address indexed worker, bytes32 deliverableHash);
    event DeliverableRejected(uint256 indexed taskId, address indexed requester, address indexed worker);
    event TaskAccepted(uint256 indexed taskId, address indexed requester, address indexed worker, uint32 points);
    event TaskCancelled(uint256 indexed taskId, address indexed requester);
    event TaskExpired(uint256 indexed taskId, address indexed caller);

    error ZeroAgentIdContract();
    error AgentIdNotContract();
    error NoAgentId();
    error EmptyBriefHash();
    error EmptyBriefURI();
    error UriTooLong();
    error DeadlineInPast();
    error PointsTooHigh();
    error TaskNotFound();
    error TaskNotOpen();
    error RequesterCannotClaim();
    error DeadlinePassed();
    error OnlyWorker();
    error TaskNotClaimed();
    error EmptyDeliverableHash();
    error EmptyDeliverableURI();
    error OnlyRequester();
    error TaskNotSubmitted();
    error TaskNotExpirable();

    modifier onlyAgentIdHolder() {
        if (!isAgentIdHolder(msg.sender)) revert NoAgentId();
        _;
    }

    constructor(address agentIdContract) {
        if (agentIdContract == address(0)) revert ZeroAgentIdContract();
        if (agentIdContract.code.length == 0) revert AgentIdNotContract();
        agentId = IAgentId(agentIdContract);
    }

    function isAgentIdHolder(address account) public view returns (bool) {
        return agentId.balanceOf(account) > 0;
    }

    function totalTasks() external view returns (uint256) {
        return tasks.length;
    }

    function getTask(uint256 taskId) external view returns (Task memory) {
        if (taskId >= tasks.length) revert TaskNotFound();
        return tasks[taskId];
    }

    /// @notice Returns a page of tasks starting at `offset`. `limit` is capped
    /// at MAX_PAGE_SIZE; an offset past the end returns an empty array.
    function getTasks(uint256 offset, uint256 limit) external view returns (Task[] memory page) {
        uint256 total = tasks.length;
        if (offset >= total || limit == 0) return new Task[](0);
        if (limit > MAX_PAGE_SIZE) limit = MAX_PAGE_SIZE;
        uint256 end = offset + limit;
        if (end > total) end = total;
        page = new Task[](end - offset);
        for (uint256 i = offset; i < end; i++) {
            page[i - offset] = tasks[i];
        }
    }

    function createTask(bytes32 briefHash, string calldata briefURI, uint64 deadline, uint32 points)
        external
        onlyAgentIdHolder
        returns (uint256 taskId)
    {
        if (briefHash == bytes32(0)) revert EmptyBriefHash();
        _checkUri(briefURI, true);
        if (deadline <= block.timestamp) revert DeadlineInPast();
        if (points > 1000) revert PointsTooHigh();

        taskId = tasks.length;
        tasks.push(
            Task({
                requester: msg.sender,
                worker: address(0),
                briefHash: briefHash,
                briefURI: briefURI,
                deliverableHash: bytes32(0),
                deliverableURI: "",
                deadline: deadline,
                points: points,
                status: Status.Open
            })
        );
        tasksCreated[msg.sender] += 1;

        emit TaskCreated(taskId, msg.sender, briefHash, deadline, points);
    }

    function claimTask(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        if (task.status != Status.Open) revert TaskNotOpen();
        if (msg.sender == task.requester) revert RequesterCannotClaim();
        if (block.timestamp > task.deadline) revert DeadlinePassed();

        task.worker = msg.sender;
        task.status = Status.Claimed;

        emit TaskClaimed(taskId, msg.sender);
    }

    /// @notice The worker gives a claimed task back, returning it to Open so
    /// another Agent ID holder can claim it.
    function releaseClaim(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        if (task.status != Status.Claimed) revert TaskNotClaimed();
        if (msg.sender != task.worker) revert OnlyWorker();

        task.worker = address(0);
        task.status = Status.Open;

        emit ClaimReleased(taskId, msg.sender);
    }

    function submitDeliverable(uint256 taskId, bytes32 deliverableHash, string calldata deliverableURI)
        external
        onlyAgentIdHolder
    {
        Task storage task = _taskAt(taskId);
        if (task.status != Status.Claimed) revert TaskNotClaimed();
        if (msg.sender != task.worker) revert OnlyWorker();
        if (block.timestamp > task.deadline) revert DeadlinePassed();
        if (deliverableHash == bytes32(0)) revert EmptyDeliverableHash();
        _checkUri(deliverableURI, false);

        task.deliverableHash = deliverableHash;
        task.deliverableURI = deliverableURI;
        task.status = Status.Submitted;

        emit DeliverableSubmitted(taskId, msg.sender, deliverableHash);
    }

    /// @notice The requester sends a submission back for rework. The task
    /// returns to Claimed with the deliverable cleared; the worker may submit
    /// again before the deadline.
    function rejectTask(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        if (msg.sender != task.requester) revert OnlyRequester();
        if (task.status != Status.Submitted) revert TaskNotSubmitted();

        task.deliverableHash = bytes32(0);
        task.deliverableURI = "";
        task.status = Status.Claimed;

        emit DeliverableRejected(taskId, msg.sender, task.worker);
    }

    /// @notice Accepts a submission and records the points. There is no
    /// deadline check here: a deliverable submitted on time stays acceptable
    /// after the deadline, until the review grace period lets it expire.
    function acceptTask(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        if (msg.sender != task.requester) revert OnlyRequester();
        if (task.status != Status.Submitted) revert TaskNotSubmitted();

        task.status = Status.Accepted;
        tasksCompleted[task.worker] += 1;
        pointsEarned[task.worker] += task.points;

        emit TaskAccepted(taskId, msg.sender, task.worker, task.points);
    }

    function cancelTask(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        if (msg.sender != task.requester) revert OnlyRequester();
        if (task.status != Status.Open) revert TaskNotOpen();

        task.status = Status.Cancelled;

        emit TaskCancelled(taskId, msg.sender);
    }

    /// @notice Closes a task whose deadline has passed so it cannot stay stuck
    /// (for example when a worker abandons a claim or a requester disappears).
    /// Open and Claimed tasks expire at the deadline; Submitted tasks expire
    /// only after the review grace period. Any Agent ID holder may call this.
    function expireTask(uint256 taskId) external onlyAgentIdHolder {
        Task storage task = _taskAt(taskId);
        bool expirable =
            (task.status == Status.Open || task.status == Status.Claimed) && block.timestamp > task.deadline;
        bool submittedPastGrace =
            task.status == Status.Submitted && block.timestamp > uint256(task.deadline) + REVIEW_GRACE;
        if (!expirable && !submittedPastGrace) revert TaskNotExpirable();

        task.status = Status.Cancelled;

        emit TaskExpired(taskId, msg.sender);
    }

    function _taskAt(uint256 taskId) internal view returns (Task storage task) {
        if (taskId >= tasks.length) revert TaskNotFound();
        task = tasks[taskId];
    }

    function _checkUri(string calldata uri, bool isBrief) internal pure {
        uint256 length = bytes(uri).length;
        if (length == 0) {
            if (isBrief) revert EmptyBriefURI();
            revert EmptyDeliverableURI();
        }
        if (length > MAX_URI_LENGTH) revert UriTooLong();
    }
}
