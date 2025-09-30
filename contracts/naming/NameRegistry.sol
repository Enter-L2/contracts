// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

/**
 * @title NameRegistry
 * @dev ENS-like naming system for Enter L2 wallets
 */
contract NameRegistry is Initializable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    struct NameRecord {
        address owner;
        address resolver;
        uint256 expiry;
        bool exists;
    }
    
    mapping(bytes32 => NameRecord) public records;
    mapping(address => string) public primaryNames;
    mapping(string => bool) public reservedNames;
    
    uint256 public registrationFee;
    uint256 public renewalFee;
    uint256 public registrationPeriod;
    uint256 public gracePeriod;
    
    uint256 public constant MIN_NAME_LENGTH = 3;
    uint256 public constant MAX_NAME_LENGTH = 32;
    
    event NameRegistered(
        string indexed name,
        bytes32 indexed nameHash,
        address indexed owner,
        uint256 expiry
    );
    
    event NameRenewed(
        string indexed name,
        bytes32 indexed nameHash,
        uint256 newExpiry
    );
    
    event NameTransferred(
        string indexed name,
        bytes32 indexed nameHash,
        address indexed from,
        address to
    );
    
    event ResolverSet(
        string indexed name,
        bytes32 indexed nameHash,
        address indexed resolver
    );
    
    event PrimaryNameSet(address indexed owner, string name);
    
    error NameTooShort();
    error NameTooLong();
    error NameNotAvailable();
    error NameExpired();
    error NotNameOwner();
    error InsufficientFee();
    error InvalidName();
    error NameReserved();
    
    function initialize(
        uint256 _registrationFee,
        uint256 _renewalFee,
        uint256 _registrationPeriod,
        uint256 _gracePeriod
    ) public initializer {
        __Ownable_init(_msgSender());
        __ReentrancyGuard_init();
        
        registrationFee = _registrationFee;
        renewalFee = _renewalFee;
        registrationPeriod = _registrationPeriod;
        gracePeriod = _gracePeriod;
    }
    
    /**
     * @dev Register a new name
     * @param name The name to register
     * @param owner The owner of the name
     * @param resolver The resolver contract address
     */
    function register(
        string calldata name,
        address owner,
        address resolver
    ) external payable nonReentrant {
        if (bytes(name).length < MIN_NAME_LENGTH) revert NameTooShort();
        if (bytes(name).length > MAX_NAME_LENGTH) revert NameTooLong();
        if (!_isValidName(name)) revert InvalidName();
        if (reservedNames[name]) revert NameReserved();
        if (msg.value < registrationFee) revert InsufficientFee();
        
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        // Check if name is available
        if (record.exists && block.timestamp <= record.expiry + gracePeriod) {
            revert NameNotAvailable();
        }
        
        uint256 expiry = block.timestamp + registrationPeriod;
        
        records[nameHash] = NameRecord({
            owner: owner,
            resolver: resolver,
            expiry: expiry,
            exists: true
        });
        
        // Set as primary name if owner doesn't have one
        if (bytes(primaryNames[owner]).length == 0) {
            primaryNames[owner] = name;
            emit PrimaryNameSet(owner, name);
        }
        
        emit NameRegistered(name, nameHash, owner, expiry);
    }
    
    /**
     * @dev Renew a name registration
     * @param name The name to renew
     */
    function renew(string calldata name) external payable nonReentrant {
        if (msg.value < renewalFee) revert InsufficientFee();
        
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        if (!record.exists) revert NameNotAvailable();
        
        // Can renew even if expired (within grace period)
        if (block.timestamp > record.expiry + gracePeriod) {
            revert NameExpired();
        }
        
        // Extend from current expiry or current time, whichever is later
        uint256 baseTime = record.expiry > block.timestamp ? record.expiry : block.timestamp;
        record.expiry = baseTime + registrationPeriod;
        
        emit NameRenewed(name, nameHash, record.expiry);
    }
    
    /**
     * @dev Transfer name ownership
     * @param name The name to transfer
     * @param newOwner The new owner address
     */
    function transfer(string calldata name, address newOwner) external {
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        if (!record.exists || block.timestamp > record.expiry) revert NameExpired();
        if (record.owner != msg.sender) revert NotNameOwner();
        
        address oldOwner = record.owner;
        record.owner = newOwner;
        
        // Update primary name if this was the old owner's primary
        if (keccak256(bytes(primaryNames[oldOwner])) == nameHash) {
            delete primaryNames[oldOwner];
        }
        
        // Set as primary for new owner if they don't have one
        if (bytes(primaryNames[newOwner]).length == 0) {
            primaryNames[newOwner] = name;
            emit PrimaryNameSet(newOwner, name);
        }
        
        emit NameTransferred(name, nameHash, oldOwner, newOwner);
    }
    
    /**
     * @dev Set resolver for a name
     * @param name The name to set resolver for
     * @param resolver The resolver contract address
     */
    function setResolver(string calldata name, address resolver) external {
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        if (!record.exists || block.timestamp > record.expiry) revert NameExpired();
        if (record.owner != msg.sender) revert NotNameOwner();
        
        record.resolver = resolver;
        emit ResolverSet(name, nameHash, resolver);
    }
    
    /**
     * @dev Set primary name for an address
     * @param name The name to set as primary
     */
    function setPrimaryName(string calldata name) external {
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        if (!record.exists || block.timestamp > record.expiry) revert NameExpired();
        if (record.owner != msg.sender) revert NotNameOwner();
        
        primaryNames[msg.sender] = name;
        emit PrimaryNameSet(msg.sender, name);
    }
    
    /**
     * @dev Reserve names for system use
     * @param names Array of names to reserve
     */
    function reserveNames(string[] calldata names) external onlyOwner {
        for (uint256 i = 0; i < names.length; i++) {
            reservedNames[names[i]] = true;
        }
    }
    
    /**
     * @dev Check if a name is available for registration
     * @param name The name to check
     * @return True if available
     */
    function isAvailable(string calldata name) external view returns (bool) {
        if (bytes(name).length < MIN_NAME_LENGTH || bytes(name).length > MAX_NAME_LENGTH) {
            return false;
        }
        if (!_isValidName(name) || reservedNames[name]) {
            return false;
        }
        
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        return !record.exists || block.timestamp > record.expiry + gracePeriod;
    }
    
    /**
     * @dev Get name record information
     * @param name The name to query
     * @return owner The owner address
     * @return resolver The resolver address
     * @return expiry The expiry timestamp
     * @return exists Whether the record exists
     */
    function getRecord(string calldata name) 
        external 
        view 
        returns (address owner, address resolver, uint256 expiry, bool exists) 
    {
        bytes32 nameHash = keccak256(bytes(name));
        NameRecord storage record = records[nameHash];
        
        return (record.owner, record.resolver, record.expiry, record.exists);
    }
    
    /**
     * @dev Validate name format
     * @param name The name to validate
     * @return True if valid
     */
    function _isValidName(string calldata name) internal pure returns (bool) {
        bytes memory nameBytes = bytes(name);
        
        for (uint256 i = 0; i < nameBytes.length; i++) {
            bytes1 char = nameBytes[i];
            
            // Allow lowercase letters, numbers, and hyphens
            if (!(char >= 0x61 && char <= 0x7A) && // a-z
                !(char >= 0x30 && char <= 0x39) && // 0-9
                char != 0x2D) { // hyphen
                return false;
            }
            
            // Cannot start or end with hyphen
            if ((i == 0 || i == nameBytes.length - 1) && char == 0x2D) {
                return false;
            }
        }
        
        return true;
    }
    
    /**
     * @dev Update registration fees (admin function)
     * @param _registrationFee New registration fee
     * @param _renewalFee New renewal fee
     */
    function updateFees(uint256 _registrationFee, uint256 _renewalFee) external onlyOwner {
        registrationFee = _registrationFee;
        renewalFee = _renewalFee;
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
}
