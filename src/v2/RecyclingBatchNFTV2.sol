// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {MaterialType} from "../common/Types.sol";
import {IRecyclingBatch} from "../interfaces/IRecyclingBatch.sol";
import {ImpactNFTBaseV2} from "./ImpactNFTBaseV2.sol";
import {BatchLib} from "./lib/BatchLib.sol";
import {IRecyclingBatchV2} from "./interfaces/IRecyclingBatchV2.sol";
import {UniqueEvidence} from "./UniqueEvidence.sol";
import {IMetadataRenderer} from "./metadata/IMetadataRenderer.sol";

/// @title RecyclingBatchNFTV2
/// @notice "Pasaporte" NFT de un lote de material reciclable con cadena de custodia completa:
///         recolección -> centro de acopio -> clasificación -> planta recicladora -> material procesado
///         -> fabricante (que lo consume al fabricar un `CircularProductNFT`).
/// @dev - El NFT siempre lo posee el custodio físico actual. Las transferencias libres están bloqueadas:
///        sólo se mueve con el handshake `dispatch` (emisor) + `acceptBatch` (receptor que pesa el lote).
///      - Control de balance de masa: cada pesaje no puede superar el anterior más una tolerancia de báscula.
///      - RAEE y baterías (Ley REP) sólo pueden recibirlos gestores con HAZARDOUS_HANDLER_ROLE
///        (autorización sanitaria D.S. 148/2003) hasta que el material esté procesado; se comprueba al despachar y al aceptar.
///
///      Cambios respecto de `RecyclingBatchNFT` (V1):
///      - Un lote no se puede registrar con la evidencia de registro de otro lote, aunque esté rechazado (un lote
///        contaminado no vuelve a entrar). Los pasos posteriores sí pueden compartir evidencia.
///        Como excepción, un segundo VERIFIER puede liberar la de uno rechazado antes de pesarse en el centro
///        (`releaseEvidence`).
///      - El JSON de `tokenURI` y `stageName` viven en `BatchMetadata`, y el pesaje y el historial en `BatchLib`
///        (tamaño del contrato).
contract RecyclingBatchNFTV2 is ImpactNFTBaseV2, UniqueEvidence, IRecyclingBatch, IRecyclingBatchV2 {
    bytes32 public constant COLLECTOR_ROLE = keccak256("COLLECTOR_ROLE");
    bytes32 public constant COLLECTION_CENTER_ROLE = keccak256("COLLECTION_CENTER_ROLE");
    bytes32 public constant RECYCLER_ROLE = keccak256("RECYCLER_ROLE");
    bytes32 public constant MANUFACTURER_ROLE = keccak256("MANUFACTURER_ROLE");
    bytes32 public constant HAZARDOUS_HANDLER_ROLE = keccak256("HAZARDOUS_HANDLER_ROLE");
    /// @notice Contratos de producto autorizados a descontar material (p.ej. CircularProductNFT).
    bytes32 public constant CONSUMER_ROLE = keccak256("CONSUMER_ROLE");

    /// @notice Tolerancia de báscula entre pesajes consecutivos (2 %).
    uint256 public constant WEIGHT_TOLERANCE_BPS = BatchLib.WEIGHT_TOLERANCE_BPS;

    mapping(uint256 => Batch) private _batches;
    mapping(uint256 => Step[]) private _steps;

    /// @notice Kilos (en gramos) recolectados por cada recolector, según el pesaje del centro de acopio.
    mapping(address => uint256) public verifiedGramsByCollector;
    mapping(MaterialType => uint256) public processedGramsByMaterial;

    constructor(address admin, string memory imageBaseURI_, IMetadataRenderer renderer_)
        ImpactNFTBaseV2("ToKlean Recycling Batch", "TKBATCH", admin, imageBaseURI_, renderer_)
    {}

    // --------------------------------------------------------- collection

    function registerCollection(
        MaterialType material,
        uint96 grams,
        string calldata origin,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external onlyRole(COLLECTOR_ROLE) whenNotPaused returns (uint256 tokenId) {
        tokenId = _mintNext(msg.sender);
        BatchLib.register(
            _batches[tokenId],
            _steps[tokenId],
            evidenceUsedBy,
            tokenId,
            material,
            grams,
            origin,
            evidenceHash,
            evidenceURI
        );
    }

    // ------------------------------------------------------ custody handoff

    /// @notice El custodio actual anuncia a quién entrega el lote. La custodia cambia sólo cuando el receptor acepta.
    function dispatch(uint256 tokenId, address to) external whenNotPaused {
        _requireTokenOwner(tokenId);
        Batch storage b = _batches[tokenId];
        if (to == msg.sender || to == address(0)) revert ZeroAddress();
        _checkRecipient(tokenId, b, to);
        BatchLib.dispatch(b, tokenId, to);
    }

    function cancelDispatch(uint256 tokenId) external whenNotPaused {
        _requireTokenOwner(tokenId);
        BatchLib.cancelDispatch(_batches[tokenId], tokenId);
    }

    /// @notice El receptor pesa el lote y acepta la custodia; el NFT se transfiere a su cuenta.
    function acceptBatch(
        uint256 tokenId,
        uint96 measuredGrams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external whenNotPaused {
        Batch storage b = _batches[tokenId];
        if (b.pendingRecipient != msg.sender) {
            revert NotPendingRecipient(tokenId, msg.sender);
        }
        // Otra vez al aceptar: los roles pueden haber cambiado desde el despacho.
        Stage arrival = _checkRecipient(tokenId, b, msg.sender);

        // Única vía por la que un lote cambia de dueño (ver `transferFrom`).
        _update(msg.sender, tokenId, address(0));

        // Comprueba el peso y la evidencia; si fallan, revierte también lo anterior.
        _advance(tokenId, arrival, measuredGrams, evidenceHash, evidenceURI);
    }

    // ------------------------------------------------------- processing

    /// @notice El centro de acopio clasifica/limpia el lote (el peso sólo puede bajar: se retiran impropios).
    function recordSorting(
        uint256 tokenId,
        uint96 sortedGrams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external whenNotPaused {
        _process(
            tokenId,
            Stage.AtCollectionCenter,
            COLLECTION_CENTER_ROLE,
            Stage.Sorted,
            sortedGrams,
            evidenceHash,
            evidenceURI
        );
    }

    /// @notice La planta recicladora registra el material de salida (pellet, fardo, lingote, fracciones RAEE...).
    function recordProcessing(
        uint256 tokenId,
        uint96 outputGrams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) external whenNotPaused {
        _process(
            tokenId, Stage.AtRecycler, RECYCLER_ROLE, Stage.Processed, outputGrams, evidenceHash, evidenceURI
        );
    }

    /// @notice Descarta un lote (contaminado, fraude, disposición final). Lo puede hacer un VERIFIER o el custodio.
    function reject(uint256 tokenId, bytes32 evidenceHash, string calldata evidenceURI)
        external
        whenNotPaused
    {
        Batch storage b = _batches[tokenId];
        if (ownerOf(tokenId) != msg.sender) _requireRole(msg.sender, VERIFIER_ROLE);
        _advance(tokenId, Stage.Rejected, b.currentGrams, evidenceHash, evidenceURI);
    }

    /// @notice Libera la evidencia de registro de un lote rechazado antes de llegar al centro de acopio, para que la use
    ///         el registro correcto. Excepcional: sólo un VERIFIER distinto del recolector y de quien lo rechazó.
    function releaseEvidence(uint256 tokenId) external onlyRole(VERIFIER_ROLE) whenNotPaused {
        BatchLib.releaseEvidence(_batches[tokenId], _steps[tokenId], evidenceUsedBy, tokenId);
    }

    /// @inheritdoc IRecyclingBatch
    function consume(uint256 tokenId, uint96 grams, address operator, uint256 productId)
        external
        onlyRole(CONSUMER_ROLE)
        whenNotPaused
    {
        if (ownerOf(tokenId) != operator) revert NotTokenOwner(tokenId, operator);
        BatchLib.consume(_batches[tokenId], tokenId, grams, operator, productId);
    }

    // -------------------------------------------------------------- views

    function getBatch(uint256 tokenId) external view returns (Batch memory) {
        _requireOwned(tokenId);
        return _batches[tokenId];
    }

    function getSteps(uint256 tokenId) external view returns (Step[] memory) {
        _requireOwned(tokenId);
        return _steps[tokenId];
    }

    function availableGrams(uint256 tokenId) external view returns (uint96) {
        _requireOwned(tokenId);
        Batch storage b = _batches[tokenId];
        if (b.stage != Stage.Processed && b.stage != Stage.AtManufacturer) return 0;
        return b.currentGrams - b.consumedGrams;
    }

    function materialOf(uint256 tokenId) external view returns (MaterialType) {
        _requireOwned(tokenId);
        return _batches[tokenId].material;
    }

    // ------------------------------------------------------------ internal

    /// @dev Requisitos de quien recibe el lote, comunes a despachar y aceptar: el rol de la etapa siguiente y, si el
    ///      material es peligroso y aún no está procesado, la autorización para manejarlo.
    function _checkRecipient(uint256 tokenId, Batch storage b, address to)
        private
        view
        returns (Stage arrival)
    {
        Stage s = b.stage;
        bytes32 role;
        if (s == Stage.Collected) (role, arrival) = (COLLECTION_CENTER_ROLE, Stage.AtCollectionCenter);
        else if (s == Stage.Sorted) (role, arrival) = (RECYCLER_ROLE, Stage.AtRecycler);
        else if (s == Stage.Processed) (role, arrival) = (MANUFACTURER_ROLE, Stage.AtManufacturer);
        else revert InvalidStage(tokenId, s);
        _requireRole(to, role);
        if (b.hazardous && s != Stage.Processed) _requireRole(to, HAZARDOUS_HANDLER_ROLE);
    }

    /// @dev Paso de proceso del custodio actual, que debe conservar su rol. Si falla, revierte toda la transacción.
    function _process(
        uint256 tokenId,
        Stage expected,
        bytes32 role,
        Stage next,
        uint96 grams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) private {
        _requireTokenOwner(tokenId);
        _requireRole(msg.sender, role);
        Stage current = _batches[tokenId].stage;
        if (current != expected) revert InvalidStage(tokenId, current);
        _advance(tokenId, next, grams, evidenceHash, evidenceURI);
    }

    /// @dev Único punto de llamada a `BatchLib.advance` (pesa menos que repetirlo).
    function _advance(
        uint256 tokenId,
        Stage stage,
        uint96 grams,
        bytes32 evidenceHash,
        string calldata evidenceURI
    ) private {
        BatchLib.advance(
            _batches[tokenId],
            _steps[tokenId],
            verifiedGramsByCollector,
            processedGramsByMaterial,
            tokenId,
            stage,
            grams,
            evidenceHash,
            evidenceURI
        );
    }

    function _requireRole(address account, bytes32 role) private view {
        if (!hasRole(role, account)) revert MissingRole(account, role);
    }

    /// @dev Bloquea las transferencias libres en la entrada: la custodia sólo cambia vía dispatch/acceptBatch.
    function transferFrom(address, address, uint256) public pure override {
        revert TransferOnlyViaHandoff();
    }

    /// @dev Cubre también `safeTransferFrom` sin `data`, que en OpenZeppelin llama a ésta.
    function safeTransferFrom(address, address, uint256, bytes memory) public pure override {
        revert TransferOnlyViaHandoff();
    }

    /// @dev Un lote no se puede ceder, así que una aprobación no tendría efecto: se rechaza en vez de engañar.
    function approve(address, uint256) public pure override {
        revert TransferOnlyViaHandoff();
    }

    function setApprovalForAll(address, bool) public pure override {
        revert TransferOnlyViaHandoff();
    }

    function isApprovedForAll(address, address) public pure override returns (bool) {
        return false;
    }
}
