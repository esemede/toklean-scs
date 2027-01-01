// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ImpactNFTBaseV2} from "./ImpactNFTBaseV2.sol";
import {TreeLib} from "./lib/TreeLib.sol";
import {ITreeV2} from "./interfaces/ITreeV2.sol";
import {UniqueEvidence} from "./UniqueEvidence.sol";
import {IMetadataRenderer} from "./metadata/IMetadataRenderer.sol";

/// @title TreeNFTV2
/// @notice NFT de un árbol plantado con trazabilidad de su crecimiento.
/// @dev Flujo:
///      1. `plant`            -> el plantador registra el árbol (foto + GPS) y recibe el NFT en estado Pending.
///      2. `verifyPlanting`   -> un VERIFIER (distinto del plantador) lo aprueba (Verified) o rechaza (Rejected)
///                               y fija la estimación de captura de CO2.
///      3. `recordCheckpoint` -> visitas periódicas de un VERIFIER: altura, salud y estado (Growing/Mature/Dead).
///      4. `reportProgress`   -> el dueño o plantador sube evidencias (fotos) entre visitas; sólo emite evento.
///      El NFT es transferible (apadrinamiento), pero el plantador original queda registrado para siempre.
///
///      Cambios respecto de `TreeNFT` (V1):
///      - Una evidencia de plantación acredita un solo árbol. Se reserva cuando un VERIFIER aprueba el árbol, no al
///        plantar: registrar es abierto, así que mientras tanto puede haber varios árboles pendientes con el mismo
///        hash y el verificador decide cuál corresponde (debe compararlos antes de aprobar; los delata el evento
///        `TreePlanted`). Una vez aprobado uno, no se pueden plantar ni aprobar otros con esa evidencia.
///      - El JSON de `tokenURI` y `statusName` viven en `TreeMetadata`, y el historial de controles en
///        `TreeLib` (tamaño del contrato).
contract TreeNFTV2 is ImpactNFTBaseV2, UniqueEvidence, ITreeV2 {
    /// @notice Tope de sanidad para la estimación de captura (un árbol adulto grande ~ 20-50 kg/año).
    uint32 public constant MAX_CO2_KG_PER_YEAR = 500;

    mapping(uint256 => Tree) private _trees;
    mapping(uint256 => Checkpoint[]) private _checkpoints;

    mapping(address => uint256) public verifiedTreesBy;
    uint256 public totalVerifiedTrees;

    constructor(address admin, string memory imageBaseURI_, IMetadataRenderer renderer_)
        ImpactNFTBaseV2("ToKlean Tree", "TKTREE", admin, imageBaseURI_, renderer_)
    {}

    // ------------------------------------------------------------ actions

    function plant(
        string calldata species,
        int32 latE6,
        int32 lonE6,
        uint64 plantedAt,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external whenNotPaused returns (uint256 tokenId) {
        _requireUnusedEvidence(evidenceHash);
        tokenId = _mintNext(msg.sender);
        TreeLib.plant(
            _trees[tokenId],
            _checkpoints[tokenId],
            tokenId,
            species,
            latE6,
            lonE6,
            plantedAt,
            evidenceHash,
            evidenceURI
        );
    }

    function verifyPlanting(
        uint256 tokenId,
        bool approved,
        uint32 co2KgPerYear,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external onlyRole(VERIFIER_ROLE) whenNotPaused {
        Tree storage t = _tree(tokenId);
        if (t.status != TreeStatus.Pending) revert InvalidStatus(tokenId, t.status);
        _requireIndependent(tokenId, t);
        _requireEvidence(evidenceHash);

        if (approved) {
            if (co2KgPerYear > MAX_CO2_KG_PER_YEAR) revert Co2EstimateTooHigh(co2KgPerYear);
            // El control 0 es siempre el de la plantación.
            _useEvidence(_checkpoints[tokenId][0].evidenceHash, tokenId);
            t.status = TreeStatus.Verified;
            t.verifiedAt = uint64(block.timestamp);
            t.co2KgPerYear = co2KgPerYear;
            unchecked {
                verifiedTreesBy[t.planter]++;
                totalVerifiedTrees++;
            }
        } else {
            t.status = TreeStatus.Rejected;
        }
        TreeLib.pushCheckpoint(
            _checkpoints[tokenId],
            tokenId,
            t.heightCm,
            approved ? 100 : 0,
            t.status,
            evidenceHash,
            evidenceURI
        );
        emit PlantingVerified(tokenId, msg.sender, approved, co2KgPerYear);
    }

    function recordCheckpoint(
        uint256 tokenId,
        uint32 heightCm,
        uint8 healthScore,
        TreeStatus newStatus,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external onlyRole(VERIFIER_ROLE) whenNotPaused {
        Tree storage t = _tree(tokenId);
        _requireIndependent(tokenId, t);
        TreeLib.recordCheckpoint(
            t, _checkpoints[tokenId], tokenId, heightCm, healthScore, newStatus, evidenceHash, evidenceURI
        );
    }

    function reportProgress(uint256 tokenId, bytes32 evidenceHash, string calldata evidenceURI)
        external
        whenNotPaused
    {
        Tree storage t = _tree(tokenId);
        if (msg.sender != ownerOf(tokenId) && msg.sender != t.planter) {
            revert NotOwnerOrPlanter(tokenId, msg.sender);
        }
        _requireEvidence(evidenceHash);
        emit ProgressReported(tokenId, msg.sender, evidenceHash, evidenceURI);
    }

    // -------------------------------------------------------------- views

    function getTree(uint256 tokenId) external view returns (Tree memory) {
        return _tree(tokenId);
    }

    function getCheckpoints(uint256 tokenId) external view returns (Checkpoint[] memory) {
        _requireOwned(tokenId);
        return _checkpoints[tokenId];
    }

    function checkpointCount(uint256 tokenId) external view returns (uint256) {
        return _checkpoints[tokenId].length;
    }

    /// @notice CO2 capturado estimado (kg) desde la verificación hasta hoy o hasta la muerte del árbol.
    function estimatedCo2Kg(uint256 tokenId) public view returns (uint256) {
        Tree storage t = _tree(tokenId);
        if (t.verifiedAt == 0) return 0;
        uint256 end = t.endedAt != 0 ? t.endedAt : block.timestamp;
        return uint256(t.co2KgPerYear) * (end - t.verifiedAt) / 365 days;
    }

    // ------------------------------------------------------------ internal

    function _tree(uint256 tokenId) internal view returns (Tree storage) {
        _requireOwned(tokenId);
        return _trees[tokenId];
    }

    /// @dev Separación de funciones: quien planta o posee el árbol no puede auto-verificarlo.
    function _requireIndependent(uint256 tokenId, Tree storage t) internal view {
        if (msg.sender == t.planter || msg.sender == ownerOf(tokenId)) {
            revert SelfVerification(tokenId, msg.sender);
        }
    }
}
