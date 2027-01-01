// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @notice Tipos, eventos y errores de `TreeNFTV2`, compartidos con su biblioteca `TreeLib`.
interface ITreeV2 {
    enum TreeStatus {
        Pending,
        Verified,
        Growing,
        Mature,
        Dead,
        Rejected
    }

    struct Tree {
        address planter;
        uint64 plantedAt;
        uint64 verifiedAt;
        uint64 endedAt;
        int32 latE6;
        int32 lonE6;
        uint32 co2KgPerYear;
        uint32 heightCm;
        TreeStatus status;
        string species;
    }

    struct Checkpoint {
        uint64 timestamp;
        uint32 heightCm;
        uint8 healthScore;
        TreeStatus status;
        address actor;
        bytes32 evidenceHash;
        string evidenceURI;
    }

    event TreePlanted(
        uint256 indexed tokenId,
        address indexed planter,
        string species,
        int32 latE6,
        int32 lonE6,
        bytes32 evidenceHash
    );
    event PlantingVerified(
        uint256 indexed tokenId, address indexed verifier, bool approved, uint32 co2KgPerYear
    );
    event CheckpointRecorded(
        uint256 indexed tokenId,
        uint256 indexed index,
        TreeStatus status,
        uint32 heightCm,
        uint8 healthScore,
        address indexed verifier
    );
    event ProgressReported(
        uint256 indexed tokenId, address indexed reporter, bytes32 evidenceHash, string evidenceURI
    );

    error InvalidStatus(uint256 tokenId, TreeStatus current);
    error InvalidTransition(TreeStatus from, TreeStatus to);
    error InvalidHealthScore(uint8 score);
    error Co2EstimateTooHigh(uint32 value);
    error PlantedInFuture(uint64 plantedAt);
    error NotOwnerOrPlanter(uint256 tokenId, address caller);
}
