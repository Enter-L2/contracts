// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "../core/IVerifier.sol";

/**
 * @title MockVerifier
 * @dev Mock verifier for testing purposes
 */
contract MockVerifier is IVerifier {
    bool public verificationResult = true;
    
    mapping(bytes32 => bool) public validProofs;
    
    event ProofVerified(
        bytes32 indexed proofHash,
        bool result
    );
    
    /**
     * @dev Set verification result for testing
     * @param result The result to return for verifications
     */
    function setVerificationResult(bool result) external {
        verificationResult = result;
    }
    
    /**
     * @dev Set specific proof as valid/invalid
     * @param proofHash Hash of the proof
     * @param isValid Whether the proof is valid
     */
    function setProofValidity(bytes32 proofHash, bool isValid) external {
        validProofs[proofHash] = isValid;
    }
    
    /**
     * @dev Verify a ZK proof for a batch of transactions
     * @param proof The ZK proof data
     * @param newStateRoot The new state root after applying transactions
     * @param oldStateRoot The previous state root
     * @param batchHash Hash of the transaction batch
     * @return True if proof is valid
     */
    function verifyBatchProof(
        ProofData calldata proof,
        bytes32 newStateRoot,
        bytes32 oldStateRoot,
        bytes32 batchHash
    ) external override returns (bool) {
        bytes32 proofHash = keccak256(
            abi.encodePacked(
                proof.proof,
                proof.publicInputs,
                newStateRoot,
                oldStateRoot,
                batchHash
            )
        );
        
        bool result = validProofs[proofHash] || verificationResult;
        
        emit ProofVerified(proofHash, result);
        
        return result;
    }
    
    /**
     * @dev Verify a ZK proof for bridge operations
     * @param proof The ZK proof data
     * @param amount The amount being bridged
     * @param recipient The recipient address
     * @param token The token address
     * @return True if proof is valid
     */
    function verifyBridgeProof(
        ProofData calldata proof,
        uint256 amount,
        address recipient,
        address token
    ) external override returns (bool) {
        bytes32 proofHash = keccak256(
            abi.encodePacked(
                proof.proof,
                proof.publicInputs,
                amount,
                recipient,
                token
            )
        );
        
        bool result = validProofs[proofHash] || verificationResult;
        
        emit ProofVerified(proofHash, result);
        
        return result;
    }
}
