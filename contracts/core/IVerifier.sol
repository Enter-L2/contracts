// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title IVerifier
 * @dev Interface for ZK proof verification
 */
interface IVerifier {
    struct ProofData {
        uint256[8] proof;
        uint256[] publicInputs;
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
    ) external view returns (bool);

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
    ) external view returns (bool);
}
