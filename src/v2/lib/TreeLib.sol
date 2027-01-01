// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ImpactNFTBaseV2} from "../ImpactNFTBaseV2.sol";
import {ITreeV2} from "../interfaces/ITreeV2.sol";

/// @title TreeLib
/// @notice Registro e historial de controles de `TreeNFTV2`.
/// @dev Biblioteca enlazada (se despliega aparte y el NFT la llama con `delegatecall`): existe porque con este código
///      dentro el NFT no cabe en el tope de gas por transacción de Sepolia. No guarda nada propio ni comprueba
///      permisos: eso lo hace el NFT antes de llamarla. Los eventos y errores salen desde la dirección del NFT.
library TreeLib {
    /// @notice Datos del árbol recién acuñado (estado Pending) y su control 0.
    function plant(
        ITreeV2.Tree storage t,
        ITreeV2.Checkpoint[] storage checkpoints,
        uint256 tokenId,
        string calldata species,
        int32 latE6,
        int32 lonE6,
        uint64 plantedAt,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external {
        if (bytes(species).length == 0) revert ImpactNFTBaseV2.EmptyString();
        if (latE6 < -90e6 || latE6 > 90e6 || lonE6 < -180e6 || lonE6 > 180e6) {
            revert ImpactNFTBaseV2.InvalidCoordinates();
        }
        if (plantedAt == 0) plantedAt = uint64(block.timestamp);
        if (plantedAt > block.timestamp) revert ITreeV2.PlantedInFuture(plantedAt);

        t.planter = msg.sender;
        t.plantedAt = plantedAt;
        t.latE6 = latE6;
        t.lonE6 = lonE6;
        t.species = species;
        // status = Pending (0)

        _pushCheckpoint(checkpoints, tokenId, 0, 0, ITreeV2.TreeStatus.Pending, evidenceHash, evidenceURI);
        emit ITreeV2.TreePlanted(tokenId, msg.sender, species, latE6, lonE6, evidenceHash);
    }

    /// @notice Visita de control: valida la transición de estado y la agrega al historial.
    function recordCheckpoint(
        ITreeV2.Tree storage t,
        ITreeV2.Checkpoint[] storage checkpoints,
        uint256 tokenId,
        uint32 heightCm,
        uint8 healthScore,
        ITreeV2.TreeStatus newStatus,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external {
        ITreeV2.TreeStatus current = t.status;
        if (
            current != ITreeV2.TreeStatus.Verified && current != ITreeV2.TreeStatus.Growing
                && current != ITreeV2.TreeStatus.Mature
        ) {
            revert ITreeV2.InvalidStatus(tokenId, current);
        }
        if (
            (newStatus != ITreeV2.TreeStatus.Growing
                    && newStatus != ITreeV2.TreeStatus.Mature
                    && newStatus != ITreeV2.TreeStatus.Dead)
                || (current == ITreeV2.TreeStatus.Mature && newStatus == ITreeV2.TreeStatus.Growing)
        ) revert ITreeV2.InvalidTransition(current, newStatus);
        if (healthScore > 100) revert ITreeV2.InvalidHealthScore(healthScore);

        t.status = newStatus;
        t.heightCm = heightCm;
        if (newStatus == ITreeV2.TreeStatus.Dead) t.endedAt = uint64(block.timestamp);

        _pushCheckpoint(checkpoints, tokenId, heightCm, healthScore, newStatus, evidenceHash, evidenceURI);
    }

    /// @notice Agrega un control sin más validación que la evidencia (lo usa `verifyPlanting`).
    function pushCheckpoint(
        ITreeV2.Checkpoint[] storage checkpoints,
        uint256 tokenId,
        uint32 heightCm,
        uint8 healthScore,
        ITreeV2.TreeStatus status,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external {
        _pushCheckpoint(checkpoints, tokenId, heightCm, healthScore, status, evidenceHash, evidenceURI);
    }

    function _pushCheckpoint(
        ITreeV2.Checkpoint[] storage checkpoints,
        uint256 tokenId,
        uint32 heightCm,
        uint8 healthScore,
        ITreeV2.TreeStatus status,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) private {
        if (evidenceHash == bytes32(0)) revert ImpactNFTBaseV2.EmptyEvidence();
        checkpoints.push(
            ITreeV2.Checkpoint({
                timestamp: uint64(block.timestamp),
                heightCm: heightCm,
                healthScore: healthScore,
                status: status,
                actor: msg.sender,
                evidenceHash: evidenceHash,
                evidenceURI: evidenceURI
            })
        );
        emit ITreeV2.CheckpointRecorded(
            tokenId, checkpoints.length - 1, status, heightCm, healthScore, msg.sender
        );
    }
}
