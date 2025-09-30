// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./IWallet.sol";

/**
 * @title MerchantWallet
 * @dev Smart wallet for merchants - can send/receive payments with whitelist controls
 */
contract MerchantWallet is IWallet, Initializable, ReentrancyGuardUpgradeable {
    using MessageHashUtils for bytes32;
    
    address public owner;
    uint256 private nonce;
    
    mapping(address => bool) public withdrawalWhitelist;
    mapping(address => bool) public authorizedOperators;
    mapping(address => uint256) public dailyWithdrawalLimits;
    mapping(address => uint256) public dailyWithdrawn;
    mapping(address => uint256) public lastWithdrawalDay;
    
    bool public whitelistEnabled;
    uint256 public defaultDailyLimit;
    
    event TransactionExecuted(
        address indexed to,
        uint256 value,
        bytes data,
        uint256 nonce,
        bool success
    );
    
    event AddressWhitelisted(address indexed addr);
    event AddressRemovedFromWhitelist(address indexed addr);
    event WhitelistToggled(bool enabled);
    event DailyLimitSet(address indexed addr, uint256 limit);
    event OperatorAuthorized(address indexed operator);
    event OperatorRevoked(address indexed operator);
    
    error UnauthorizedSender();
    error InvalidSignature();
    error InvalidNonce();
    error AddressNotWhitelisted();
    error DailyLimitExceeded();
    error InvalidAmount();
    
    modifier onlyOwnerOrOperator() {
        if (msg.sender != owner && !authorizedOperators[msg.sender]) {
            revert UnauthorizedSender();
        }
        _;
    }
    
    function initialize(
        address _owner,
        bool _whitelistEnabled,
        uint256 _defaultDailyLimit
    ) public initializer {
        __ReentrancyGuard_init();
        owner = _owner;
        nonce = 0;
        whitelistEnabled = _whitelistEnabled;
        defaultDailyLimit = _defaultDailyLimit;
    }
    
    /**
     * @dev Execute a transaction with whitelist and limit checks
     * @param txn The transaction to execute
     * @param signature The signature authorizing the transaction
     * @return success Whether the transaction succeeded
     */
    function executeTransaction(
        Transaction calldata txn,
        bytes calldata signature
    ) external override nonReentrant returns (bool success) {
        // Verify nonce
        if (txn.nonce != nonce) revert InvalidNonce();
        
        // Verify signature
        bytes32 txnHash = keccak256(
            abi.encodePacked(
                address(this),
                txn.to,
                txn.value,
                txn.data,
                txn.nonce
            )
        );
        
        address signer = ECDSA.recover(txnHash.toEthSignedMessageHash(), signature);
        if (signer != owner && !authorizedOperators[signer]) {
            revert InvalidSignature();
        }
        
        // Check whitelist for withdrawals
        if (txn.value > 0 && whitelistEnabled) {
            if (!withdrawalWhitelist[txn.to]) revert AddressNotWhitelisted();
            
            // Check daily limits
            _checkDailyLimit(txn.to, txn.value);
        }
        
        // Increment nonce
        nonce++;
        
        // Execute transaction
        (success, ) = txn.to.call{value: txn.value}(txn.data);
        
        // Update daily withdrawal tracking
        if (success && txn.value > 0) {
            _updateDailyWithdrawal(txn.to, txn.value);
        }
        
        emit TransactionExecuted(txn.to, txn.value, txn.data, txn.nonce, success);
    }
    
    /**
     * @dev Add address to withdrawal whitelist
     * @param addr The address to whitelist
     */
    function addToWhitelist(address addr) external onlyOwnerOrOperator {
        withdrawalWhitelist[addr] = true;
        emit AddressWhitelisted(addr);
    }
    
    /**
     * @dev Remove address from withdrawal whitelist
     * @param addr The address to remove
     */
    function removeFromWhitelist(address addr) external onlyOwnerOrOperator {
        withdrawalWhitelist[addr] = false;
        emit AddressRemovedFromWhitelist(addr);
    }
    
    /**
     * @dev Toggle whitelist enforcement
     * @param enabled Whether to enable whitelist
     */
    function toggleWhitelist(bool enabled) external onlyOwnerOrOperator {
        whitelistEnabled = enabled;
        emit WhitelistToggled(enabled);
    }
    
    /**
     * @dev Set daily withdrawal limit for an address
     * @param addr The address to set limit for
     * @param limit The daily limit amount
     */
    function setDailyLimit(address addr, uint256 limit) external onlyOwnerOrOperator {
        dailyWithdrawalLimits[addr] = limit;
        emit DailyLimitSet(addr, limit);
    }
    
    /**
     * @dev Authorize an operator for this wallet
     * @param operator The operator address to authorize
     */
    function authorizeOperator(address operator) external {
        require(msg.sender == owner, "Only owner can authorize operators");
        authorizedOperators[operator] = true;
        emit OperatorAuthorized(operator);
    }
    
    /**
     * @dev Revoke operator authorization
     * @param operator The operator address to revoke
     */
    function revokeOperator(address operator) external {
        require(msg.sender == owner, "Only owner can revoke operators");
        authorizedOperators[operator] = false;
        emit OperatorRevoked(operator);
    }
    
    /**
     * @dev Check daily withdrawal limit
     * @param addr The address to check
     * @param amount The withdrawal amount
     */
    function _checkDailyLimit(address addr, uint256 amount) internal view {
        uint256 currentDay = block.timestamp / 1 days;
        uint256 limit = dailyWithdrawalLimits[addr];
        if (limit == 0) limit = defaultDailyLimit;
        
        uint256 todayWithdrawn = 0;
        if (lastWithdrawalDay[addr] == currentDay) {
            todayWithdrawn = dailyWithdrawn[addr];
        }
        
        if (todayWithdrawn + amount > limit) revert DailyLimitExceeded();
    }
    
    /**
     * @dev Update daily withdrawal tracking
     * @param addr The address that withdrew
     * @param amount The withdrawal amount
     */
    function _updateDailyWithdrawal(address addr, uint256 amount) internal {
        uint256 currentDay = block.timestamp / 1 days;
        
        if (lastWithdrawalDay[addr] != currentDay) {
            dailyWithdrawn[addr] = 0;
            lastWithdrawalDay[addr] = currentDay;
        }
        
        dailyWithdrawn[addr] += amount;
    }
    
    /**
     * @dev Get wallet type
     * @return The wallet type (MERCHANT)
     */
    function getWalletType() external pure override returns (WalletType) {
        return WalletType.MERCHANT;
    }
    
    /**
     * @dev Check if an address is authorized to operate this wallet
     * @param operator The address to check
     * @return True if authorized
     */
    function isAuthorized(address operator) external view override returns (bool) {
        return operator == owner || authorizedOperators[operator];
    }
    
    /**
     * @dev Get the current nonce for transactions
     * @return The current nonce
     */
    function getNonce() external view override returns (uint256) {
        return nonce;
    }
    
    /**
     * @dev Check if address is whitelisted
     * @param addr The address to check
     * @return True if whitelisted or whitelist disabled
     */
    function isWhitelisted(address addr) external view returns (bool) {
        return !whitelistEnabled || withdrawalWhitelist[addr];
    }
    
    /**
     * @dev Get remaining daily withdrawal limit
     * @param addr The address to check
     * @return The remaining limit for today
     */
    function getRemainingDailyLimit(address addr) external view returns (uint256) {
        uint256 currentDay = block.timestamp / 1 days;
        uint256 limit = dailyWithdrawalLimits[addr];
        if (limit == 0) limit = defaultDailyLimit;
        
        uint256 todayWithdrawn = 0;
        if (lastWithdrawalDay[addr] == currentDay) {
            todayWithdrawn = dailyWithdrawn[addr];
        }
        
        return limit > todayWithdrawn ? limit - todayWithdrawn : 0;
    }
}
