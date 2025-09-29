// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title IWallet
 * @dev Interface for Enter L2 smart wallets
 */
interface IWallet {
    enum WalletType {
        CONSUMER,
        MERCHANT
    }
    
    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        uint256 nonce;
    }
    
    /**
     * @dev Execute a transaction
     * @param txn The transaction to execute
     * @param signature The signature authorizing the transaction
     * @return success Whether the transaction succeeded
     */
    function executeTransaction(
        Transaction calldata txn,
        bytes calldata signature
    ) external returns (bool success);
    
    /**
     * @dev Get wallet type
     * @return The wallet type (CONSUMER or MERCHANT)
     */
    function getWalletType() external view returns (WalletType);
    
    /**
     * @dev Check if an address is authorized to operate this wallet
     * @param operator The address to check
     * @return True if authorized
     */
    function isAuthorized(address operator) external view returns (bool);
    
    /**
     * @dev Get the current nonce for transactions
     * @return The current nonce
     */
    function getNonce() external view returns (uint256);
}
