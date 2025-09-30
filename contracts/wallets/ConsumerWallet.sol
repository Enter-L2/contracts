// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./IWallet.sol";

/**
 * @title ConsumerWallet
 * @dev Smart wallet for consumers - can only receive payments from merchants
 */
contract ConsumerWallet is IWallet, Initializable, ReentrancyGuardUpgradeable {
    using MessageHashUtils for bytes32;
    
    address public owner;
    uint256 private nonce;
    
    mapping(address => bool) public authorizedMerchants;
    mapping(address => bool) public authorizedOperators;
    
    event TransactionExecuted(
        address indexed to,
        uint256 value,
        bytes data,
        uint256 nonce,
        bool success
    );
    
    event MerchantAuthorized(address indexed merchant);
    event MerchantRevoked(address indexed merchant);
    event OperatorAuthorized(address indexed operator);
    event OperatorRevoked(address indexed operator);
    
    error UnauthorizedSender();
    error InvalidSignature();
    error InvalidNonce();
    error TransferNotAllowed();
    error OnlyReceiveFromMerchants();
    
    modifier onlyOwnerOrOperator() {
        if (msg.sender != owner && !authorizedOperators[msg.sender]) {
            revert UnauthorizedSender();
        }
        _;
    }
    
    function initialize(address _owner) public initializer {
        __ReentrancyGuard_init();
        owner = _owner;
        nonce = 0;
    }
    
    /**
     * @dev Execute a transaction (restricted for consumer wallets)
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
        
        // Consumer wallets can only receive payments, not send them
        // Exception: Can interact with naming system and staking contracts
        if (txn.value > 0) revert TransferNotAllowed();
        
        // Increment nonce
        nonce++;
        
        // Execute transaction
        (success, ) = txn.to.call{value: txn.value}(txn.data);
        
        emit TransactionExecuted(txn.to, txn.value, txn.data, txn.nonce, success);
    }
    
    /**
     * @dev Authorize a merchant to send payments to this wallet
     * @param merchant The merchant address to authorize
     */
    function authorizeMerchant(address merchant) external onlyOwnerOrOperator {
        authorizedMerchants[merchant] = true;
        emit MerchantAuthorized(merchant);
    }
    
    /**
     * @dev Revoke merchant authorization
     * @param merchant The merchant address to revoke
     */
    function revokeMerchant(address merchant) external onlyOwnerOrOperator {
        authorizedMerchants[merchant] = false;
        emit MerchantRevoked(merchant);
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
     * @dev Receive function - only accepts payments from authorized merchants
     */
    receive() external payable {
        if (!authorizedMerchants[msg.sender]) {
            revert OnlyReceiveFromMerchants();
        }
    }
    
    /**
     * @dev Get wallet type
     * @return The wallet type (CONSUMER)
     */
    function getWalletType() external pure override returns (WalletType) {
        return WalletType.CONSUMER;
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
     * @dev Check if a merchant is authorized
     * @param merchant The merchant address to check
     * @return True if authorized
     */
    function isMerchantAuthorized(address merchant) external view returns (bool) {
        return authorizedMerchants[merchant];
    }
}
