// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {MaterialType, MaterialNames} from "../../common/Types.sol";
import {ImpactNFTBaseV2} from "../ImpactNFTBaseV2.sol";
import {UniqueEvidence} from "../UniqueEvidence.sol";
import {IRecyclingBatchV2} from "../interfaces/IRecyclingBatchV2.sol";

/// @title BatchLib
/// @notice Balance de masa e historial de pasos de `RecyclingBatchNFTV2`.
/// @dev Biblioteca enlazada (se despliega aparte y el NFT la llama con `delegatecall`): existe porque con este código
///      dentro el NFT no cabe en el tope de gas por transacción de Sepolia. No guarda nada propio ni comprueba
///      permisos: eso lo hace el NFT antes de llamarla. Los eventos y errores salen desde la dirección del NFT.
library BatchLib {
    using MaterialNames for MaterialType;

    /// @notice Tolerancia de báscula entre pesajes consecutivos (2 %).
    uint256 internal constant WEIGHT_TOLERANCE_BPS = 200;

    function register(
        IRecyclingBatchV2.Batch storage b,
        IRecyclingBatchV2.Step[] storage steps,
        mapping(bytes32 => uint256) storage evidenceUsedBy,
        uint256 tokenId,
        MaterialType material,
        uint96 grams,
        string calldata origin,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external {
        if (grams == 0) revert IRecyclingBatchV2.InvalidWeight(grams);
        if (bytes(origin).length == 0) revert ImpactNFTBaseV2.EmptyString();

        b.material = material;
        b.hazardous = material.isHazardous();
        b.createdAt = uint64(block.timestamp);
        b.collector = msg.sender;
        b.declaredGrams = grams;
        b.currentGrams = grams;
        b.origin = origin;
        // stage = Collected (0)

        emit IRecyclingBatchV2.BatchRegistered(tokenId, msg.sender, material, grams, origin);
        _pushStep(steps, tokenId, IRecyclingBatchV2.Stage.Collected, grams, evidenceHash, evidenceURI);
        uint256 usedBy = evidenceUsedBy[evidenceHash];
        if (usedBy != 0) revert UniqueEvidence.EvidenceAlreadyUsed(evidenceHash, usedBy);
        evidenceUsedBy[evidenceHash] = tokenId;
    }

    /// @notice Lleva el lote a `stage` con un nuevo pesaje. Sólo al cambiar de custodio (otra báscula) el peso puede
    ///         subir dentro de la tolerancia; al procesar sólo puede bajar.
    function advance(
        IRecyclingBatchV2.Batch storage b,
        IRecyclingBatchV2.Step[] storage steps,
        mapping(address => uint256) storage verifiedGramsByCollector,
        mapping(MaterialType => uint256) storage processedGramsByMaterial,
        uint256 tokenId,
        IRecyclingBatchV2.Stage stage,
        uint96 grams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external {
        if (grams == 0) revert IRecyclingBatchV2.InvalidWeight(grams);
        IRecyclingBatchV2.Stage current = b.stage;
        if (
            stage == IRecyclingBatchV2.Stage.Rejected
                && (current == IRecyclingBatchV2.Stage.Consumed
                    || current == IRecyclingBatchV2.Stage.Rejected
                    || b.consumedGrams != 0)
        ) revert IRecyclingBatchV2.InvalidStage(tokenId, current);
        uint96 previous = b.currentGrams;
        bool withTolerance = stage == IRecyclingBatchV2.Stage.AtCollectionCenter
            || stage == IRecyclingBatchV2.Stage.AtRecycler || stage == IRecyclingBatchV2.Stage.AtManufacturer;
        uint256 max =
            withTolerance ? uint256(previous) * (10_000 + WEIGHT_TOLERANCE_BPS) / 10_000 : uint256(previous);
        if (grams > max) revert IRecyclingBatchV2.WeightExceedsTolerance(previous, grams);

        if (stage == IRecyclingBatchV2.Stage.AtCollectionCenter) {
            verifiedGramsByCollector[b.collector] += grams;
        } else if (stage == IRecyclingBatchV2.Stage.Processed) {
            processedGramsByMaterial[b.material] += grams;
        }
        b.stage = stage;
        b.currentGrams = grams;
        b.pendingRecipient = address(0);
        _pushStep(steps, tokenId, stage, grams, evidenceHash, evidenceURI);
    }

    /// @notice Anuncia la entrega a `to`. El NFT ya comprobó custodia y roles.
    function dispatch(IRecyclingBatchV2.Batch storage b, uint256 tokenId, address to) external {
        IRecyclingBatchV2.Stage stage = b.stage;
        if (stage == IRecyclingBatchV2.Stage.Processed && b.consumedGrams != 0) {
            revert IRecyclingBatchV2.PartiallyConsumed(tokenId);
        }
        b.pendingRecipient = to;
        emit IRecyclingBatchV2.BatchDispatched(tokenId, msg.sender, to, stage);
    }

    /// @notice Descuenta material ya procesado para un producto.
    function consume(
        IRecyclingBatchV2.Batch storage b,
        uint256 tokenId,
        uint96 grams,
        address operator,
        uint256 productId
    ) external {
        if (b.stage != IRecyclingBatchV2.Stage.Processed && b.stage != IRecyclingBatchV2.Stage.AtManufacturer)
        {
            revert IRecyclingBatchV2.InvalidStage(tokenId, b.stage);
        }
        if (grams == 0) revert IRecyclingBatchV2.InvalidWeight(grams);
        uint96 available = b.currentGrams - b.consumedGrams;
        if (grams > available) revert IRecyclingBatchV2.InsufficientMaterial(available, grams);

        b.consumedGrams += grams;
        b.pendingRecipient = address(0);
        if (b.consumedGrams == b.currentGrams) b.stage = IRecyclingBatchV2.Stage.Consumed;
        emit IRecyclingBatchV2.BatchConsumed(tokenId, productId, operator, grams);
    }

    function cancelDispatch(IRecyclingBatchV2.Batch storage b, uint256 tokenId) external {
        if (b.pendingRecipient == address(0)) revert IRecyclingBatchV2.NoPendingDispatch(tokenId);
        b.pendingRecipient = address(0);
        emit IRecyclingBatchV2.DispatchCancelled(tokenId, msg.sender);
    }

    /// @notice Libera la evidencia de registro de un lote rechazado que nunca llegó al centro de acopio: una vez pesado
    ///         allí ya acreditó gramos, y su evidencia no puede acreditar otro lote.
    function releaseEvidence(
        IRecyclingBatchV2.Batch storage b,
        IRecyclingBatchV2.Step[] storage steps,
        mapping(bytes32 => uint256) storage evidenceUsedBy,
        uint256 tokenId
    ) external {
        if (b.stage != IRecyclingBatchV2.Stage.Rejected) {
            revert IRecyclingBatchV2.InvalidStage(tokenId, b.stage);
        }
        // Sólo registro y rechazo: el lote no cambió de custodio, que sigue siendo el recolector.
        if (steps.length != 2) revert IRecyclingBatchV2.EvidenceAlreadyCredited(tokenId);
        if (msg.sender == b.collector || msg.sender == steps[1].actor) {
            revert ImpactNFTBaseV2.SelfVerification(tokenId, msg.sender);
        }
        bytes32 evidenceHash = steps[0].evidenceHash; // el paso 0 es siempre el registro
        // Ya liberada (quizá reservada después por otro lote): no hay nada que liberar.
        if (evidenceUsedBy[evidenceHash] != tokenId) revert IRecyclingBatchV2.EvidenceNotHeld(tokenId);
        delete evidenceUsedBy[evidenceHash];
        emit IRecyclingBatchV2.EvidenceReleased(tokenId, evidenceHash, msg.sender);
    }

    function _pushStep(
        IRecyclingBatchV2.Step[] storage steps,
        uint256 tokenId,
        IRecyclingBatchV2.Stage stage,
        uint96 grams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) private {
        if (evidenceHash == bytes32(0)) revert ImpactNFTBaseV2.EmptyEvidence();
        steps.push(
            IRecyclingBatchV2.Step({
                stage: stage,
                actor: msg.sender,
                timestamp: uint64(block.timestamp),
                measuredGrams: grams,
                evidenceHash: evidenceHash,
                evidenceURI: evidenceURI
            })
        );
        emit IRecyclingBatchV2.StepRecorded(tokenId, steps.length - 1, stage, msg.sender, grams, evidenceHash);
    }
}
