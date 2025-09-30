// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

/**
 * @title PhoneResolver
 * @dev Resolves phone numbers to wallet addresses for Enter L2
 */
contract PhoneResolver is Initializable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    struct PhoneRecord {
        address wallet;
        bool verified;
        uint256 timestamp;
        bytes32 verificationHash;
    }
    
    mapping(bytes32 => PhoneRecord) public phoneRecords;
    mapping(address => bytes32) public walletToPhone;
    mapping(address => bool) public authorizedVerifiers;
    
    uint256 public verificationFee;
    uint256 public verificationExpiry;
    
    event PhoneRegistered(
        bytes32 indexed phoneHash,
        address indexed wallet,
        uint256 timestamp
    );
    
    event PhoneVerified(
        bytes32 indexed phoneHash,
        address indexed wallet,
        address indexed verifier
    );
    
    event PhoneUnregistered(
        bytes32 indexed phoneHash,
        address indexed wallet
    );
    
    event VerifierAuthorized(address indexed verifier);
    event VerifierRevoked(address indexed verifier);
    
    error PhoneAlreadyRegistered();
    error PhoneNotRegistered();
    error NotPhoneOwner();
    error NotAuthorizedVerifier();
    error VerificationExpired();
    error InsufficientFee();
    error WalletAlreadyHasPhone();
    
    modifier onlyAuthorizedVerifier() {
        if (!authorizedVerifiers[msg.sender]) revert NotAuthorizedVerifier();
        _;
    }
    
    function initialize(
        uint256 _verificationFee,
        uint256 _verificationExpiry
    ) public initializer {
        __Ownable_init(_msgSender());
        __ReentrancyGuard_init();
        
        verificationFee = _verificationFee;
        verificationExpiry = _verificationExpiry;
    }
    
    /**
     * @dev Register a phone number to a wallet
     * @param phoneHash Hash of the phone number (for privacy)
     * @param wallet The wallet address to associate
     * @param verificationHash Hash used for verification process
     */
    function registerPhone(
        bytes32 phoneHash,
        address wallet,
        bytes32 verificationHash
    ) external payable nonReentrant {
        if (msg.value < verificationFee) revert InsufficientFee();
        if (phoneRecords[phoneHash].wallet != address(0)) revert PhoneAlreadyRegistered();
        if (walletToPhone[wallet] != bytes32(0)) revert WalletAlreadyHasPhone();
        
        phoneRecords[phoneHash] = PhoneRecord({
            wallet: wallet,
            verified: false,
            timestamp: block.timestamp,
            verificationHash: verificationHash
        });
        
        walletToPhone[wallet] = phoneHash;
        
        emit PhoneRegistered(phoneHash, wallet, block.timestamp);
    }
    
    /**
     * @dev Verify a phone number registration
     * @param phoneHash Hash of the phone number
     * @param verificationCode The verification code sent to the phone
     */
    function verifyPhone(
        bytes32 phoneHash,
        string calldata verificationCode
    ) external onlyAuthorizedVerifier {
        PhoneRecord storage record = phoneRecords[phoneHash];
        
        if (record.wallet == address(0)) revert PhoneNotRegistered();
        if (block.timestamp > record.timestamp + verificationExpiry) {
            revert VerificationExpired();
        }
        
        // Verify the code matches the stored hash
        bytes32 codeHash = keccak256(abi.encodePacked(verificationCode, phoneHash));
        require(codeHash == record.verificationHash, "Invalid verification code");
        
        record.verified = true;
        
        emit PhoneVerified(phoneHash, record.wallet, msg.sender);
    }
    
    /**
     * @dev Unregister a phone number
     * @param phoneHash Hash of the phone number to unregister
     */
    function unregisterPhone(bytes32 phoneHash) external {
        PhoneRecord storage record = phoneRecords[phoneHash];
        
        if (record.wallet == address(0)) revert PhoneNotRegistered();
        if (record.wallet != msg.sender && !authorizedVerifiers[msg.sender]) {
            revert NotPhoneOwner();
        }
        
        address wallet = record.wallet;
        delete phoneRecords[phoneHash];
        delete walletToPhone[wallet];
        
        emit PhoneUnregistered(phoneHash, wallet);
    }
    
    /**
     * @dev Resolve phone hash to wallet address
     * @param phoneHash Hash of the phone number
     * @return wallet The associated wallet address
     * @return verified Whether the phone is verified
     */
    function resolvePhone(bytes32 phoneHash) 
        external 
        view 
        returns (address wallet, bool verified) 
    {
        PhoneRecord storage record = phoneRecords[phoneHash];
        return (record.wallet, record.verified);
    }
    
    /**
     * @dev Get phone hash for a wallet
     * @param wallet The wallet address
     * @return phoneHash The associated phone hash
     */
    function getPhoneForWallet(address wallet) external view returns (bytes32 phoneHash) {
        return walletToPhone[wallet];
    }
    
    /**
     * @dev Check if a phone number is registered and verified
     * @param phoneHash Hash of the phone number
     * @return True if registered and verified
     */
    function isPhoneVerified(bytes32 phoneHash) external view returns (bool) {
        PhoneRecord storage record = phoneRecords[phoneHash];
        return record.wallet != address(0) && record.verified;
    }
    
    /**
     * @dev Authorize a verifier
     * @param verifier The address to authorize
     */
    function authorizeVerifier(address verifier) external onlyOwner {
        authorizedVerifiers[verifier] = true;
        emit VerifierAuthorized(verifier);
    }
    
    /**
     * @dev Revoke verifier authorization
     * @param verifier The address to revoke
     */
    function revokeVerifier(address verifier) external onlyOwner {
        authorizedVerifiers[verifier] = false;
        emit VerifierRevoked(verifier);
    }
    
    /**
     * @dev Update verification parameters
     * @param _verificationFee New verification fee
     * @param _verificationExpiry New verification expiry time
     */
    function updateVerificationParams(
        uint256 _verificationFee,
        uint256 _verificationExpiry
    ) external onlyOwner {
        verificationFee = _verificationFee;
        verificationExpiry = _verificationExpiry;
    }
    
    /**
     * @dev Generate phone hash (utility function)
     * @param phoneNumber The phone number (e.g., "+1234567890")
     * @param salt Random salt for privacy
     * @return The phone hash
     */
    function generatePhoneHash(
        string calldata phoneNumber,
        bytes32 salt
    ) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(phoneNumber, salt));
    }
    
    /**
     * @dev Generate verification hash
     * @param verificationCode The verification code
     * @param phoneHash The phone hash
     * @return The verification hash
     */
    function generateVerificationHash(
        string calldata verificationCode,
        bytes32 phoneHash
    ) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(verificationCode, phoneHash));
    }
    
    /**
     * @dev Withdraw collected fees
     * @param to The address to send fees to
     */
    function withdrawFees(address payable to) external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No fees to withdraw");
        to.transfer(balance);
    }
    
    /**
     * @dev Clean up expired unverified registrations
     * @param phoneHashes Array of phone hashes to clean up
     */
    function cleanupExpiredRegistrations(bytes32[] calldata phoneHashes) external {
        for (uint256 i = 0; i < phoneHashes.length; i++) {
            PhoneRecord storage record = phoneRecords[phoneHashes[i]];
            
            if (record.wallet != address(0) && 
                !record.verified && 
                block.timestamp > record.timestamp + verificationExpiry) {
                
                address wallet = record.wallet;
                delete phoneRecords[phoneHashes[i]];
                delete walletToPhone[wallet];
                
                emit PhoneUnregistered(phoneHashes[i], wallet);
            }
        }
    }
}
