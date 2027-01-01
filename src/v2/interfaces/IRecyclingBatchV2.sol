// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {MaterialType} from "../../common/Types.sol";

/// @notice Tipos, eventos y errores de `RecyclingBatchNFTV2`, compartidos con su biblioteca `BatchLib`.
interface IRecyclingBatchV2 {
    enum Stage {
        Collected,
        AtCollectionCenter,
        Sorted,
        AtRecycler,
        Processed,
        AtManufacturer,
        Consumed,
        Rejected
    }

    struct Batch {
        MaterialType material;
        Stage stage;
        bool hazardous;
        uint64 createdAt;
        address collector;
        address pendingRecipient;
        uint96 declaredGrams;
        uint96 currentGrams;
        uint96 consumedGrams;
        string origin;
    }

    struct Step {
        Stage stage;
        address actor;
        uint64 timestamp;
        uint96 measuredGrams;
        bytes32 evidenceHash;
        string evidenceURI;
    }

    event BatchRegistered(
        uint256 indexed tokenId,
        address indexed collector,
        MaterialType indexed material,
        uint96 grams,
        string origin
    );
    event BatchDispatched(uint256 indexed tokenId, address indexed from, address indexed to, Stage stage);
    event DispatchCancelled(uint256 indexed tokenId, address indexed by);
    event StepRecorded(
        uint256 indexed tokenId,
        uint256 index,
        Stage indexed stage,
        address indexed actor,
        uint96 grams,
        bytes32 evidenceHash
    );
    event BatchConsumed(
        uint256 indexed tokenId, uint256 indexed productId, address indexed operator, uint96 grams
    );

    event EvidenceReleased(uint256 indexed tokenId, bytes32 indexed evidenceHash, address indexed verifier);

    error InvalidStage(uint256 tokenId, Stage stage);
    error MissingRole(address account, bytes32 role);
    error NotPendingRecipient(uint256 tokenId, address caller);
    error EvidenceAlreadyCredited(uint256 tokenId);
    error EvidenceNotHeld(uint256 tokenId);
    error NoPendingDispatch(uint256 tokenId);
    error InvalidWeight(uint96 grams);
    error WeightExceedsTolerance(uint96 previous, uint96 measured);
    error InsufficientMaterial(uint96 available, uint96 requested);
    error PartiallyConsumed(uint256 tokenId);
    error TransferOnlyViaHandoff();
}
