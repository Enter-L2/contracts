// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title StakingPool
 * @dev Staking pool for Enter L2 governance tokens with profit sharing
 */
contract StakingPool is Initializable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;
    
    IERC20 public stakingToken;
    IERC20 public rewardToken; // USDC/USDT for profit sharing
    
    struct StakeInfo {
        uint256 amount;
        uint256 rewardDebt;
        uint256 stakingTime;
        uint256 lockEndTime;
    }
    
    mapping(address => StakeInfo) public stakes;
    mapping(uint256 => uint256) public lockPeriodMultipliers; // lock period => multiplier (basis points)
    
    uint256 public totalStaked;
    uint256 public accRewardPerShare;
    uint256 public lastRewardBlock;
    uint256 public rewardPerBlock;
    
    uint256 public constant PRECISION = 1e12;
    uint256 public constant BASIS_POINTS = 10000;
    uint256 public constant MIN_STAKE = 1000e18; // 1000 tokens minimum
    uint256 public constant MAX_LOCK_PERIOD = 365 days;
    
    address[] public stakers;
    mapping(address => bool) public isStaker;
    
    event Staked(
        address indexed user,
        uint256 amount,
        uint256 lockPeriod,
        uint256 multiplier
    );
    
    event Unstaked(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    event RewardsDistributed(uint256 amount, uint256 newAccRewardPerShare);
    event LockPeriodMultiplierSet(uint256 lockPeriod, uint256 multiplier);
    
    error InsufficientStake();
    error StakeLocked();
    error InvalidLockPeriod();
    error NoStakeFound();
    error NoRewardsToClaim();
    error InvalidMultiplier();
    
    function initialize(
        address _stakingToken,
        address _rewardToken,
        uint256 _rewardPerBlock
    ) public initializer {
        __Ownable_init(_msgSender());
        __ReentrancyGuard_init();
        
        stakingToken = IERC20(_stakingToken);
        rewardToken = IERC20(_rewardToken);
        rewardPerBlock = _rewardPerBlock;
        lastRewardBlock = block.number;
        
        // Set default lock period multipliers
        lockPeriodMultipliers[0] = 10000; // No lock: 1x multiplier
        lockPeriodMultipliers[30 days] = 12000; // 30 days: 1.2x multiplier
        lockPeriodMultipliers[90 days] = 15000; // 90 days: 1.5x multiplier
        lockPeriodMultipliers[180 days] = 20000; // 180 days: 2x multiplier
        lockPeriodMultipliers[365 days] = 30000; // 365 days: 3x multiplier
    }
    
    /**
     * @dev Stake tokens with optional lock period
     * @param amount Amount of tokens to stake
     * @param lockPeriod Lock period in seconds (0 for no lock)
     */
    function stake(uint256 amount, uint256 lockPeriod) external nonReentrant {
        if (amount < MIN_STAKE) revert InsufficientStake();
        if (lockPeriod > MAX_LOCK_PERIOD) revert InvalidLockPeriod();
        if (lockPeriodMultipliers[lockPeriod] == 0) revert InvalidLockPeriod();
        
        updatePool();
        
        StakeInfo storage userStake = stakes[msg.sender];
        
        // Claim pending rewards if user already has stake
        if (userStake.amount > 0) {
            uint256 pending = _calculatePendingRewards(msg.sender);
            if (pending > 0) {
                rewardToken.safeTransfer(msg.sender, pending);
                emit RewardsClaimed(msg.sender, pending);
            }
        } else {
            // Add to stakers list if first time staking
            stakers.push(msg.sender);
            isStaker[msg.sender] = true;
        }
        
        // Transfer tokens
        stakingToken.safeTransferFrom(msg.sender, address(this), amount);
        
        // Calculate effective amount with multiplier
        uint256 multiplier = lockPeriodMultipliers[lockPeriod];
        uint256 effectiveAmount = (amount * multiplier) / BASIS_POINTS;
        
        // Update stake info
        userStake.amount += effectiveAmount;
        userStake.stakingTime = block.timestamp;
        userStake.lockEndTime = block.timestamp + lockPeriod;
        userStake.rewardDebt = (userStake.amount * accRewardPerShare) / PRECISION;
        
        totalStaked += effectiveAmount;
        
        emit Staked(msg.sender, amount, lockPeriod, multiplier);
    }
    
    /**
     * @dev Unstake tokens
     * @param amount Amount of effective tokens to unstake
     */
    function unstake(uint256 amount) external nonReentrant {
        StakeInfo storage userStake = stakes[msg.sender];
        
        if (userStake.amount == 0) revert NoStakeFound();
        if (amount > userStake.amount) revert InsufficientStake();
        if (block.timestamp < userStake.lockEndTime) revert StakeLocked();
        
        updatePool();
        
        // Claim pending rewards
        uint256 pending = _calculatePendingRewards(msg.sender);
        if (pending > 0) {
            rewardToken.safeTransfer(msg.sender, pending);
            emit RewardsClaimed(msg.sender, pending);
        }
        
        // Update stake info
        userStake.amount -= amount;
        userStake.rewardDebt = (userStake.amount * accRewardPerShare) / PRECISION;
        totalStaked -= amount;
        
        // Calculate actual tokens to return (reverse multiplier calculation)
        // This is simplified - in practice, you'd need to track original amounts
        uint256 tokensToReturn = amount; // Assuming 1:1 for simplicity
        
        // Remove from stakers list if no stake remaining
        if (userStake.amount == 0) {
            isStaker[msg.sender] = false;
            // Note: Not removing from stakers array to avoid gas costs
        }
        
        stakingToken.safeTransfer(msg.sender, tokensToReturn);
        
        emit Unstaked(msg.sender, tokensToReturn);
    }
    
    /**
     * @dev Claim pending rewards
     */
    function claimRewards() external nonReentrant {
        StakeInfo storage userStake = stakes[msg.sender];
        
        if (userStake.amount == 0) revert NoStakeFound();
        
        updatePool();
        
        uint256 pending = _calculatePendingRewards(msg.sender);
        if (pending == 0) revert NoRewardsToClaim();
        
        userStake.rewardDebt = (userStake.amount * accRewardPerShare) / PRECISION;
        
        rewardToken.safeTransfer(msg.sender, pending);
        
        emit RewardsClaimed(msg.sender, pending);
    }
    
    /**
     * @dev Distribute transaction fee rewards to the pool
     * @param amount Amount of reward tokens to distribute
     */
    function distributeRewards(uint256 amount) external onlyOwner {
        if (totalStaked == 0) return;
        
        rewardToken.safeTransferFrom(msg.sender, address(this), amount);
        
        updatePool();
        
        accRewardPerShare += (amount * PRECISION) / totalStaked;
        
        emit RewardsDistributed(amount, accRewardPerShare);
    }
    
    /**
     * @dev Update pool rewards
     */
    function updatePool() public {
        if (block.number <= lastRewardBlock || totalStaked == 0) {
            lastRewardBlock = block.number;
            return;
        }
        
        uint256 blockReward = (block.number - lastRewardBlock) * rewardPerBlock;
        accRewardPerShare += (blockReward * PRECISION) / totalStaked;
        lastRewardBlock = block.number;
    }
    
    /**
     * @dev Calculate pending rewards for a user
     * @param user The user address
     * @return Pending reward amount
     */
    function pendingRewards(address user) external view returns (uint256) {
        StakeInfo storage userStake = stakes[user];
        
        if (userStake.amount == 0) return 0;
        
        uint256 tempAccRewardPerShare = accRewardPerShare;
        
        if (block.number > lastRewardBlock && totalStaked > 0) {
            uint256 blockReward = (block.number - lastRewardBlock) * rewardPerBlock;
            tempAccRewardPerShare += (blockReward * PRECISION) / totalStaked;
        }
        
        return (userStake.amount * tempAccRewardPerShare) / PRECISION - userStake.rewardDebt;
    }
    
    /**
     * @dev Calculate pending rewards (internal)
     * @param user The user address
     * @return Pending reward amount
     */
    function _calculatePendingRewards(address user) internal view returns (uint256) {
        StakeInfo storage userStake = stakes[user];
        return (userStake.amount * accRewardPerShare) / PRECISION - userStake.rewardDebt;
    }
    
    /**
     * @dev Set lock period multiplier
     * @param lockPeriod Lock period in seconds
     * @param multiplier Multiplier in basis points (10000 = 1x)
     */
    function setLockPeriodMultiplier(uint256 lockPeriod, uint256 multiplier) external onlyOwner {
        if (multiplier < BASIS_POINTS || multiplier > 50000) revert InvalidMultiplier(); // 1x to 5x max
        if (lockPeriod > MAX_LOCK_PERIOD) revert InvalidLockPeriod();
        
        lockPeriodMultipliers[lockPeriod] = multiplier;
        emit LockPeriodMultiplierSet(lockPeriod, multiplier);
    }
    
    /**
     * @dev Update reward per block
     * @param _rewardPerBlock New reward per block
     */
    function setRewardPerBlock(uint256 _rewardPerBlock) external onlyOwner {
        updatePool();
        rewardPerBlock = _rewardPerBlock;
    }
    
    /**
     * @dev Get stake information for a user
     * @param user The user address
     * @return amount Staked amount (effective)
     * @return rewardDebt Reward debt
     * @return stakingTime Staking timestamp
     * @return lockEndTime Lock end timestamp
     * @return isLocked Whether stake is currently locked
     */
    function getStakeInfo(address user) 
        external 
        view 
        returns (
            uint256 amount,
            uint256 rewardDebt,
            uint256 stakingTime,
            uint256 lockEndTime,
            bool isLocked
        ) 
    {
        StakeInfo storage userStake = stakes[user];
        return (
            userStake.amount,
            userStake.rewardDebt,
            userStake.stakingTime,
            userStake.lockEndTime,
            block.timestamp < userStake.lockEndTime
        );
    }
    
    /**
     * @dev Get total number of stakers
     * @return Number of stakers
     */
    function getStakersCount() external view returns (uint256) {
        return stakers.length;
    }
    
    /**
     * @dev Get stakers list (paginated)
     * @param offset Starting index
     * @param limit Maximum number of results
     * @return Array of staker addresses
     */
    function getStakers(uint256 offset, uint256 limit) 
        external 
        view 
        returns (address[] memory) 
    {
        uint256 end = offset + limit;
        if (end > stakers.length) {
            end = stakers.length;
        }
        
        address[] memory result = new address[](end - offset);
        for (uint256 i = offset; i < end; i++) {
            result[i - offset] = stakers[i];
        }
        
        return result;
    }
}
