// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title RateLimiter — On-chain rate limiting with token bucket algorithm
/// @notice Configurable per-user and global rate limits for contract calls and token transfers
contract RateLimiter {
    struct Bucket {
        uint256 tokens;
        uint256 lastRefill;
    }

    struct LimitConfig {
        uint256 maxTokens;    // bucket capacity
        uint256 refillRate;   // tokens per second
        uint256 costPerCall;  // tokens consumed per call
        bool enabled;
    }

    address public owner;
    mapping(bytes32 => LimitConfig) public limits;     // limitId => config
    mapping(bytes32 => mapping(address => Bucket)) public userBuckets; // limitId => user => bucket
    mapping(bytes32 => Bucket) public globalBuckets;   // limitId => global bucket
    bool public globalEnabled;

    bytes32[] public limitIds;

    event LimitCreated(bytes32 indexed id, uint256 maxTokens, uint256 refillRate, uint256 costPerCall);
    event LimitUpdated(bytes32 indexed id, uint256 maxTokens, uint256 refillRate, uint256 costPerCall);
    event LimitToggled(bytes32 indexed id, bool enabled);
    event RateLimited(bytes32 indexed id, address indexed user);
    event Consumed(bytes32 indexed id, address indexed user, uint256 cost);

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }

    constructor() {
        owner = msg.sender;
        globalEnabled = true;
    }

    function createLimit(
        bytes32 _id, uint256 _maxTokens, uint256 _refillRate, uint256 _costPerCall
    ) external onlyOwner {
        require(limits[_id].maxTokens == 0, "exists");
        require(_maxTokens > 0, "zero max");
        require(_refillRate > 0, "zero rate");
        require(_costPerCall > 0 && _costPerCall <= _maxTokens, "invalid cost");

        limits[_id] = LimitConfig(_maxTokens, _refillRate, _costPerCall, true);
        globalBuckets[_id] = Bucket(_maxTokens, block.timestamp);
        limitIds.push(_id);

        emit LimitCreated(_id, _maxTokens, _refillRate, _costPerCall);
    }

    function updateLimit(
        bytes32 _id, uint256 _maxTokens, uint256 _refillRate, uint256 _costPerCall
    ) external onlyOwner {
        require(limits[_id].maxTokens > 0, "not found");
        require(_maxTokens > 0 && _refillRate > 0, "zero param");
        require(_costPerCall > 0 && _costPerCall <= _maxTokens, "invalid cost");

        limits[_id].maxTokens = _maxTokens;
        limits[_id].refillRate = _refillRate;
        limits[_id].costPerCall = _costPerCall;

        emit LimitUpdated(_id, _maxTokens, _refillRate, _costPerCall);
    }

    function toggleLimit(bytes32 _id, bool _enabled) external onlyOwner {
        require(limits[_id].maxTokens > 0, "not found");
        limits[_id].enabled = _enabled;
        emit LimitToggled(_id, _enabled);
    }

    function setGlobalEnabled(bool _enabled) external onlyOwner {
        globalEnabled = _enabled;
    }

    /// @notice Check and consume rate limit for a user
    function consume(bytes32 _id, address _user) external returns (bool) {
        LimitConfig storage cfg = limits[_id];
        require(cfg.maxTokens > 0, "not found");
        if (!globalEnabled) return true;
        if (!cfg.enabled) return true;

        // Refill user bucket
        Bucket storage ub = userBuckets[_id][_user];
        if (ub.lastRefill == 0) {
            ub.tokens = cfg.maxTokens;
            ub.lastRefill = block.timestamp;
        } else {
            uint256 elapsed = block.timestamp - ub.lastRefill;
            uint256 refill = elapsed * cfg.refillRate;
            ub.tokens = _min(ub.tokens + refill, cfg.maxTokens);
            ub.lastRefill = block.timestamp;
        }

        // Refill global bucket
        Bucket storage gb = globalBuckets[_id];
        {
            uint256 elapsed = block.timestamp - gb.lastRefill;
            uint256 refill = elapsed * cfg.refillRate * 10; // global = 10x user
            gb.tokens = _min(gb.tokens + refill, cfg.maxTokens * 10);
            gb.lastRefill = block.timestamp;
        }

        // Check both
        if (ub.tokens < cfg.costPerCall || gb.tokens < cfg.costPerCall) {
            emit RateLimited(_id, _user);
            return false;
        }

        ub.tokens -= cfg.costPerCall;
        gb.tokens -= cfg.costPerCall;

        emit Consumed(_id, _user, cfg.costPerCall);
        return true;
    }

    /// @notice Check remaining tokens for user (view, approximate)
    function remaining(bytes32 _id, address _user) external view returns (uint256) {
        LimitConfig storage cfg = limits[_id];
        if (cfg.maxTokens == 0) return 0;
        Bucket storage ub = userBuckets[_id][_user];
        if (ub.lastRefill == 0) return cfg.maxTokens;
        uint256 elapsed = block.timestamp - ub.lastRefill;
        uint256 refill = elapsed * cfg.refillRate;
        return _min(ub.tokens + refill, cfg.maxTokens);
    }

    function limitCount() external view returns (uint256) { return limitIds.length; }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) { return a < b ? a : b; }
}
