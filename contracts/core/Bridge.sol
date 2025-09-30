// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./IVerifier.sol";

/**
 * @title Bridge
 * @dev Handles deposits and withdrawals between L1 and L2
 */
contract Bridge is Initializable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;
    
    IVerifier public verifier;
    
    // Supported stablecoins
    mapping(address => bool) public supportedTokens;
    mapping(address => uint256) public totalDeposited;
    mapping(address => uint256) public totalWithdrawn;
    
    // Withdrawal tracking
    mapping(bytes32 => bool) public processedWithdrawals;
    mapping(address => mapping(uint256 => bool)) public userNonces;
    
    uint256 public constant MIN_DEPOSIT = 1e6; // 1 USDC/USDT (6 decimals)
    uint256 public constant MAX_DEPOSIT = 1000000e6; // 1M USDC/USDT
    uint256 public constant WITHDRAWAL_DELAY = 1 days;
    
    struct WithdrawalRequest {
        address user;
        address token;
        uint256 amount;
        uint256 timestamp;
        bool processed;
    }
    
    mapping(bytes32 => WithdrawalRequest) public withdrawalRequests;
    
    event Deposit(
        address indexed user,
        address indexed token,
        uint256 amount,
        bytes32 indexed l2TxHash
    );
    
    event WithdrawalRequested(
        bytes32 indexed withdrawalId,
        address indexed user,
        address indexed token,
        uint256 amount
    );
    
    event WithdrawalProcessed(
        bytes32 indexed withdrawalId,
        address indexed user,
        address indexed token,
        uint256 amount
    );
    
    error UnsupportedToken();
    error InvalidAmount();
    error WithdrawalAlreadyProcessed();
    error WithdrawalNotReady();
    error InvalidProof();
    error NonceAlreadyUsed();
    
    function initialize(address _verifier) public initializer {
        __Ownable_init(_msgSender());
        __ReentrancyGuard_init();
        
        verifier = IVerifier(_verifier);
    }
    
    /**
     * @dev Add a supported token (USDC/USDT)
     * @param token The token contract address
     */
    function addSupportedToken(address token) external onlyOwner {
        supportedTokens[token] = true;
    }
    
    /**
     * @dev Remove a supported token
     * @param token The token contract address
     */
    function removeSupportedToken(address token) external onlyOwner {
        supportedTokens[token] = false;
    }
    
    /**
     * @dev Deposit tokens to L2
     * @param token The token to deposit
     * @param amount The amount to deposit
     * @param l2Recipient The L2 address to receive the tokens
     */
    function deposit(
        address token,
        uint256 amount,
        address l2Recipient
    ) external nonReentrant {
        if (!supportedTokens[token]) revert UnsupportedToken();
        if (amount < MIN_DEPOSIT || amount > MAX_DEPOSIT) revert InvalidAmount();
        
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        totalDeposited[token] += amount;
        
        bytes32 l2TxHash = keccak256(
            abi.encodePacked(
                msg.sender,
                l2Recipient,
                token,
                amount,
                block.timestamp,
                block.number
            )
        );
        
        emit Deposit(msg.sender, token, amount, l2TxHash);
    }
    
    /**
     * @dev Request withdrawal from L2 to L1
     * @param token The token to withdraw
     * @param amount The amount to withdraw
     * @param nonce User nonce to prevent replay
     * @param proof ZK proof of L2 balance
     */
    function requestWithdrawal(
        address token,
        uint256 amount,
        uint256 nonce,
        IVerifier.ProofData calldata proof
    ) external nonReentrant {
        if (!supportedTokens[token]) revert UnsupportedToken();
        if (userNonces[msg.sender][nonce]) revert NonceAlreadyUsed();
        
        // Verify ZK proof of L2 balance
        bool isValid = verifier.verifyBridgeProof(proof, amount, msg.sender, token);
        if (!isValid) revert InvalidProof();
        
        bytes32 withdrawalId = keccak256(
            abi.encodePacked(msg.sender, token, amount, nonce, block.timestamp)
        );
        
        withdrawalRequests[withdrawalId] = WithdrawalRequest({
            user: msg.sender,
            token: token,
            amount: amount,
            timestamp: block.timestamp,
            processed: false
        });
        
        userNonces[msg.sender][nonce] = true;
        
        emit WithdrawalRequested(withdrawalId, msg.sender, token, amount);
    }
    
    /**
     * @dev Process a withdrawal request after delay period
     * @param withdrawalId The withdrawal request ID
     */
    function processWithdrawal(bytes32 withdrawalId) external nonReentrant {
        WithdrawalRequest storage request = withdrawalRequests[withdrawalId];
        
        if (request.processed) revert WithdrawalAlreadyProcessed();
        if (block.timestamp < request.timestamp + WITHDRAWAL_DELAY) revert WithdrawalNotReady();
        
        request.processed = true;
        totalWithdrawn[request.token] += request.amount;
        
        IERC20(request.token).safeTransfer(request.user, request.amount);
        
        emit WithdrawalProcessed(withdrawalId, request.user, request.token, request.amount);
    }
    
    /**
     * @dev Get bridge statistics
     * @param token The token address
     * @return deposited Total deposited amount
     * @return withdrawn Total withdrawn amount
     * @return balance Current bridge balance
     */
    function getBridgeStats(address token) 
        external 
        view 
        returns (uint256 deposited, uint256 withdrawn, uint256 balance) 
    {
        deposited = totalDeposited[token];
        withdrawn = totalWithdrawn[token];
        balance = IERC20(token).balanceOf(address(this));
    }
}
