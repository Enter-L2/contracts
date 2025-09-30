// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "./IVerifier.sol";

/**
 * @title StateManager
 * @dev Manages the L2 state root and batch submissions
 */
contract StateManager is Initializable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    IVerifier public verifier;
    
    bytes32 public currentStateRoot;
    uint256 public currentBatchNumber;
    
    mapping(uint256 => bytes32) public batchRoots;
    mapping(uint256 => uint256) public batchTimestamps;
    mapping(bytes32 => bool) public processedBatches;
    
    uint256 public constant FINALIZATION_PERIOD = 7 days;
    uint256 public constant MAX_BATCH_SIZE = 1000;
    
    event BatchSubmitted(
        uint256 indexed batchNumber,
        bytes32 indexed batchRoot,
        bytes32 newStateRoot,
        uint256 timestamp
    );
    
    event BatchFinalized(uint256 indexed batchNumber, bytes32 indexed batchRoot);
    
    error InvalidProof();
    error BatchAlreadyProcessed();
    error BatchTooLarge();
    error NotFinalized();
    
    function initialize(address _verifier, bytes32 _genesisStateRoot) public initializer {
        __Ownable_init(_msgSender());
        __ReentrancyGuard_init();
        
        verifier = IVerifier(_verifier);
        currentStateRoot = _genesisStateRoot;
        currentBatchNumber = 0;
    }
    
    /**
     * @dev Submit a new batch with ZK proof
     * @param proof The ZK proof for the batch
     * @param newStateRoot The new state root after applying the batch
     * @param batchHash Hash of the transaction batch
     * @param transactionCount Number of transactions in the batch
     */
    function submitBatch(
        IVerifier.ProofData calldata proof,
        bytes32 newStateRoot,
        bytes32 batchHash,
        uint256 transactionCount
    ) external onlyOwner nonReentrant {
        if (processedBatches[batchHash]) revert BatchAlreadyProcessed();
        if (transactionCount > MAX_BATCH_SIZE) revert BatchTooLarge();
        
        // Verify the ZK proof
        bool isValid = verifier.verifyBatchProof(
            proof,
            newStateRoot,
            currentStateRoot,
            batchHash
        );
        
        if (!isValid) revert InvalidProof();
        
        // Update state
        currentBatchNumber++;
        batchRoots[currentBatchNumber] = batchHash;
        batchTimestamps[currentBatchNumber] = block.timestamp;
        processedBatches[batchHash] = true;
        currentStateRoot = newStateRoot;
        
        emit BatchSubmitted(currentBatchNumber, batchHash, newStateRoot, block.timestamp);
    }
    
    /**
     * @dev Finalize a batch after the finalization period
     * @param batchNumber The batch number to finalize
     */
    function finalizeBatch(uint256 batchNumber) external {
        require(batchNumber <= currentBatchNumber, "Batch does not exist");
        require(
            block.timestamp >= batchTimestamps[batchNumber] + FINALIZATION_PERIOD,
            "Finalization period not met"
        );
        
        emit BatchFinalized(batchNumber, batchRoots[batchNumber]);
    }
    
    /**
     * @dev Get batch information
     * @param batchNumber The batch number
     * @return batchRoot The batch root hash
     * @return timestamp The batch submission timestamp
     * @return isFinalized Whether the batch is finalized
     */
    function getBatchInfo(uint256 batchNumber) 
        external 
        view 
        returns (bytes32 batchRoot, uint256 timestamp, bool isFinalized) 
    {
        batchRoot = batchRoots[batchNumber];
        timestamp = batchTimestamps[batchNumber];
        isFinalized = block.timestamp >= timestamp + FINALIZATION_PERIOD;
    }
    
    /**
     * @dev Update the verifier contract (admin function)
     * @param _newVerifier The new verifier contract address
     */
    function updateVerifier(address _newVerifier) external onlyOwner {
        verifier = IVerifier(_newVerifier);
    }
}
