// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/proxy/Clones.sol";
import "./ConsumerWallet.sol";
import "./MerchantWallet.sol";
import "./IWallet.sol";

/**
 * @title WalletFactory
 * @dev Factory contract for creating consumer and merchant wallets
 */
contract WalletFactory is Initializable, OwnableUpgradeable {
    using Clones for address;
    
    address public consumerWalletImplementation;
    address public merchantWalletImplementation;
    
    mapping(address => address) public userWallets;
    mapping(address => IWallet.WalletType) public walletTypes;
    mapping(IWallet.WalletType => uint256) public walletCounts;
    
    address[] public allWallets;
    
    event WalletCreated(
        address indexed user,
        address indexed wallet,
        IWallet.WalletType walletType
    );
    
    event ImplementationUpdated(
        IWallet.WalletType walletType,
        address oldImplementation,
        address newImplementation
    );
    
    error WalletAlreadyExists();
    error InvalidWalletType();
    error ImplementationNotSet();
    
    function initialize(
        address _consumerImplementation,
        address _merchantImplementation
    ) public initializer {
        __Ownable_init(_msgSender());
        
        consumerWalletImplementation = _consumerImplementation;
        merchantWalletImplementation = _merchantImplementation;
    }
    
    /**
     * @dev Create a consumer wallet for a user
     * @param user The user address that will own the wallet
     * @return wallet The address of the created wallet
     */
    function createConsumerWallet(address user) external returns (address wallet) {
        if (userWallets[user] != address(0)) revert WalletAlreadyExists();
        if (consumerWalletImplementation == address(0)) revert ImplementationNotSet();
        
        wallet = consumerWalletImplementation.clone();
        ConsumerWallet(payable(wallet)).initialize(user);
        
        userWallets[user] = wallet;
        walletTypes[wallet] = IWallet.WalletType.CONSUMER;
        walletCounts[IWallet.WalletType.CONSUMER]++;
        allWallets.push(wallet);
        
        emit WalletCreated(user, wallet, IWallet.WalletType.CONSUMER);
    }
    
    /**
     * @dev Create a merchant wallet for a user
     * @param user The user address that will own the wallet
     * @param whitelistEnabled Whether to enable withdrawal whitelist
     * @param defaultDailyLimit Default daily withdrawal limit
     * @return wallet The address of the created wallet
     */
    function createMerchantWallet(
        address user,
        bool whitelistEnabled,
        uint256 defaultDailyLimit
    ) external returns (address wallet) {
        if (userWallets[user] != address(0)) revert WalletAlreadyExists();
        if (merchantWalletImplementation == address(0)) revert ImplementationNotSet();
        
        wallet = merchantWalletImplementation.clone();
        MerchantWallet(payable(wallet)).initialize(user, whitelistEnabled, defaultDailyLimit);
        
        userWallets[user] = wallet;
        walletTypes[wallet] = IWallet.WalletType.MERCHANT;
        walletCounts[IWallet.WalletType.MERCHANT]++;
        allWallets.push(wallet);
        
        emit WalletCreated(user, wallet, IWallet.WalletType.MERCHANT);
    }
    
    /**
     * @dev Update consumer wallet implementation
     * @param newImplementation The new implementation address
     */
    function updateConsumerImplementation(address newImplementation) external onlyOwner {
        address oldImplementation = consumerWalletImplementation;
        consumerWalletImplementation = newImplementation;
        
        emit ImplementationUpdated(
            IWallet.WalletType.CONSUMER,
            oldImplementation,
            newImplementation
        );
    }
    
    /**
     * @dev Update merchant wallet implementation
     * @param newImplementation The new implementation address
     */
    function updateMerchantImplementation(address newImplementation) external onlyOwner {
        address oldImplementation = merchantWalletImplementation;
        merchantWalletImplementation = newImplementation;
        
        emit ImplementationUpdated(
            IWallet.WalletType.MERCHANT,
            oldImplementation,
            newImplementation
        );
    }
    
    /**
     * @dev Get wallet address for a user
     * @param user The user address
     * @return The wallet address (zero if none exists)
     */
    function getWallet(address user) external view returns (address) {
        return userWallets[user];
    }
    
    /**
     * @dev Get wallet type for a wallet address
     * @param wallet The wallet address
     * @return The wallet type
     */
    function getWalletType(address wallet) external view returns (IWallet.WalletType) {
        return walletTypes[wallet];
    }
    
    /**
     * @dev Check if a user has a wallet
     * @param user The user address
     * @return True if user has a wallet
     */
    function hasWallet(address user) external view returns (bool) {
        return userWallets[user] != address(0);
    }
    
    /**
     * @dev Get total number of wallets
     * @return The total number of created wallets
     */
    function getTotalWallets() external view returns (uint256) {
        return allWallets.length;
    }
    
    /**
     * @dev Get wallet count by type
     * @param walletType The wallet type to count
     * @return The number of wallets of the specified type
     */
    function getWalletCount(IWallet.WalletType walletType) external view returns (uint256) {
        return walletCounts[walletType];
    }
    
    /**
     * @dev Get all wallet addresses (paginated)
     * @param offset The starting index
     * @param limit The maximum number of results
     * @return wallets Array of wallet addresses
     * @return total Total number of wallets
     */
    function getWallets(uint256 offset, uint256 limit) 
        external 
        view 
        returns (address[] memory wallets, uint256 total) 
    {
        total = allWallets.length;
        
        if (offset >= total) {
            return (new address[](0), total);
        }
        
        uint256 end = offset + limit;
        if (end > total) {
            end = total;
        }
        
        wallets = new address[](end - offset);
        for (uint256 i = offset; i < end; i++) {
            wallets[i - offset] = allWallets[i];
        }
    }
    
    /**
     * @dev Predict wallet address for a user
     * @param user The user address
     * @param walletType The type of wallet to create
     * @return The predicted wallet address
     */
    function predictWalletAddress(address user, IWallet.WalletType walletType) 
        external 
        view 
        returns (address) 
    {
        address implementation;
        if (walletType == IWallet.WalletType.CONSUMER) {
            implementation = consumerWalletImplementation;
        } else {
            implementation = merchantWalletImplementation;
        }
        
        return implementation.predictDeterministicAddress(
            keccak256(abi.encodePacked(user)),
            address(this)
        );
    }
}
