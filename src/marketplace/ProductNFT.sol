// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ToKleanToken} from "../token/ToKleanToken.sol";
import {ProductImpact} from "./ProductImpact.sol";
import {ToKleanMarketplace} from "./ToKleanMarketplace.sol";

/// @title ProductNFT
/// @notice NFT que una tienda vende como un producto más del marketplace. La tienda crea una edición de `supply` unidades
///         sobre una publicación suya (1 = pieza completa, N = fracciones) e imprime un QR por unidad. Quien compró
///         escanea el QR tras completarse el pedido: valida la recepción, recibe la unidad (ERC-1155) y, si la edición
///         tiene un pasaporte certificado, se le acredita el impacto del material reciclado y una recompensa.
/// @dev - id del token = id de la edición = id de la publicación: hay como máximo una edición por publicación.
///      - Reclamar exige dos pruebas: el pedido `Completed` de quien llama y la firma de la llave del QR. La firma cubre
///        la cuenta que reclama, así que copiarla de la mempool no sirve.
///      - El impacto vive en `ProductImpact` (contrato gemelo): juntos pesan ~16 KB y en Sepolia sólo caben ~10 KB
///        por transacción (~1.542 gas por byte, tope de 16,78 M).
///      - Recompensa: parte (máx. 50 %) de la comisión que pagó ese pedido, en el mismo token, desde el saldo de este
///        contrato. Siempre es menor que la comisión: comprarse a uno mismo pierde dinero. No emite tokens.
///      - Las transferencias y los registros no se bloquean con la pausa: sólo crear ediciones y reclamar.
contract ProductNFT is ERC1155, AccessControl, Pausable, ReentrancyGuard {
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    uint256 private constant BPS = 10_000;
    uint256 private constant MAX_REWARD_SHARE_BPS = 5000;
    uint256 private constant MAX_KEYS_PER_CALL = 100;
    uint256 private constant MAX_URI_LENGTH = 256;

    struct Edition {
        address merchant;
        uint32 supply;
        uint32 claimed;
        uint256 passportId; // 0 = sin pasaporte (no acredita impacto)
        uint256 ideaId; // 0 = sin idea
    }

    struct Unit {
        address key; // dirección de la llave impresa en el QR
        bool claimed;
    }

    ToKleanMarketplace public immutable marketplace;
    ToKleanToken public immutable token;
    /// @notice Pasaportes vinculados, tabla de CO2e e impacto acreditado por cuenta.
    ProductImpact public immutable impact;

    /// @notice Parte de la comisión del pedido que vuelve al comprador al reclamar.
    uint16 public rewardShareBps;

    mapping(uint256 editionId => Edition) private _editions;
    mapping(uint256 editionId => string) private _uris;
    mapping(uint256 editionId => mapping(uint256 unitIndex => Unit)) public units;
    mapping(uint256 orderId => uint256) public claimedOfOrder;

    event EditionCreated(
        uint256 indexed editionId,
        address indexed merchant,
        uint256 indexed passportId,
        uint256 ideaId,
        uint32 supply,
        string uri
    );
    event UnitKeysSet(uint256 indexed editionId, uint256 firstUnit, address[] keys);
    event UnitClaimed(
        uint256 indexed editionId, address indexed claimer, uint256 indexed orderId, uint256 unitIndex
    );
    /// @dev `paid` false: fondo insuficiente, token en pausa o cuenta que lo rechaza. No se paga después.
    event RewardSettled(
        uint256 indexed orderId, address indexed claimer, uint256 indexed tokenId, uint256 amount, bool paid
    );
    event FundReceived(address indexed from, uint256 indexed tokenId, uint256 amount);
    event FundWithdrawn(address indexed to, uint256 indexed tokenId, uint256 amount);
    event RewardShareUpdated(uint16 bps);

    // Sin argumentos: cada uno cuesta ~30 bytes de código y el tamaño está en el límite.
    error ZeroAddress();
    error WrongImpact();
    error InvalidSupply();
    error InvalidUri();
    error NotSeller();
    error EditionExists();
    error InvalidKeys();
    error UnitAlreadyClaimed();
    error UnknownUnit();
    error BadClaimSignature();
    error OrderFullyClaimed();
    error ValueTooHigh();
    error DirectTransferNotAllowed();

    /// @dev El resto de contratos se lee del marketplace para que no se pueda cablear una combinación incoherente.
    constructor(ToKleanMarketplace marketplace_, ProductImpact impact_, address admin) ERC1155("") {
        if (admin == address(0)) revert ZeroAddress();
        if (impact_.nft() != address(this) || impact_.marketplace() != marketplace_) {
            revert WrongImpact();
        }
        marketplace = marketplace_;
        impact = impact_;
        token = marketplace_.token();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
        _setRewardShare(2500);
    }

    // ================================================================== tienda

    /// @notice Crea la edición de una publicación propia (los permisos y vínculos los valida `ProductImpact.link`). `ideaId` y `passportId` son opcionales (0). Con pasaporte, la
    ///         idea es la que lo inspiró: se puede omitir, pero no declarar otra.
    function createEdition(
        uint256 listingId,
        uint32 supply,
        string calldata uri_,
        uint256 ideaId,
        uint256 passportId
    ) external whenNotPaused {
        if (supply == 0) revert InvalidSupply();
        if (_editions[listingId].supply != 0) revert EditionExists();
        uint256 len = bytes(uri_).length;
        if (len == 0 || len > MAX_URI_LENGTH) revert InvalidUri();

        ideaId = impact.link(listingId, msg.sender, supply, passportId, ideaId);
        _editions[listingId] = Edition(msg.sender, supply, 0, passportId, ideaId);
        _uris[listingId] = uri_;
        emit EditionCreated(listingId, msg.sender, passportId, ideaId, supply, uri_);
    }

    /// @notice Registra las llaves de los QR de las unidades `firstUnit`, `firstUnit + 1`... Las unidades sin reclamar se
    ///         pueden volver a registrar (QR perdido o filtrado).
    function setUnitKeys(uint256 editionId, uint256 firstUnit, address[] calldata keys) external {
        Edition storage e = _editions[editionId];
        if (e.merchant != msg.sender) revert NotSeller();
        if (keys.length == 0 || keys.length > MAX_KEYS_PER_CALL) revert InvalidKeys();
        for (uint256 i; i < keys.length; ++i) {
            uint256 unitIndex = firstUnit + i;
            if (unitIndex >= e.supply) revert UnknownUnit();
            if (keys[i] == address(0)) revert InvalidKeys();
            Unit storage u = units[editionId][unitIndex];
            if (u.claimed) revert UnitAlreadyClaimed();
            u.key = keys[i];
        }
        emit UnitKeysSet(editionId, firstUnit, keys);
    }

    // ================================================================== comprador

    /// @notice Reclama una unidad con el pedido completado y la firma EIP-191 de la llave del QR sobre `claimDigest`.
    function claim(uint256 editionId, uint256 unitIndex, uint256 orderId, bytes calldata signature)
        external
        whenNotPaused
        nonReentrant
    {
        (uint256 qty, uint256 fee, uint256 paymentId) = impact.checkOrder(orderId, editionId, msg.sender);
        if (claimedOfOrder[orderId] >= qty) revert OrderFullyClaimed();

        Unit storage u = units[editionId][unitIndex];
        if (u.key == address(0)) revert UnknownUnit();
        if (u.claimed) revert UnitAlreadyClaimed();
        bytes32 digest =
            MessageHashUtils.toEthSignedMessageHash(claimDigest(editionId, unitIndex, msg.sender));
        // Una firma inválida da address(0), que nunca es una llave registrada.
        (address signer,,) = ECDSA.tryRecover(digest, signature);
        if (signer != u.key) revert BadClaimSignature();

        u.claimed = true;
        claimedOfOrder[orderId] += 1;
        Edition storage e = _editions[editionId];
        e.claimed += 1;
        emit UnitClaimed(editionId, msg.sender, orderId, unitIndex);
        if (e.passportId != 0) {
            impact.credit(msg.sender, editionId, unitIndex, e.passportId, e.supply);
        }

        _mint(msg.sender, editionId, 1, "");

        // Cada unidad recibe a la baja (comisión * share / qty) y share <= 50 %: el pedido entero recibe menos que `fee`.
        uint256 reward = fee * rewardShareBps / BPS / qty;
        if (reward != 0) {
            bool paid;
            try token.safeTransferFrom(address(this), msg.sender, paymentId, reward, "") {
                paid = true;
            } catch {}
            emit RewardSettled(orderId, msg.sender, paymentId, reward, paid);
        }
    }

    // ================================================================== administración

    function setRewardShare(uint16 bps) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _setRewardShare(bps);
    }

    /// @notice Retira saldo del fondo de recompensas (p. ej. para migrar a otra versión). El fondo es promocional: no se
    ///         le debe a nadie, porque cada recompensa se paga o se descarta en el propio reclamo.
    function withdrawFund(address to, uint256 tokenId, uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) {
        emit FundWithdrawn(to, tokenId, amount);
        token.safeTransferFrom(address(this), to, tokenId, amount, "");
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ================================================================== vistas

    function getEdition(uint256 editionId) external view returns (Edition memory) {
        return _editions[editionId];
    }

    function uri(uint256 editionId) public view override returns (string memory) {
        return _uris[editionId];
    }

    /// @notice Lo que firma la llave del QR con `personal_sign` (32 bytes).
    function claimDigest(uint256 editionId, uint256 unitIndex, address claimer)
        public
        view
        returns (bytes32)
    {
        return keccak256(abi.encode(block.chainid, address(this), editionId, unitIndex, claimer));
    }

    // ================================================================== internos

    function _setRewardShare(uint16 bps) private {
        if (bps > MAX_REWARD_SHARE_BPS) revert ValueTooHigh();
        rewardShareBps = bps;
        emit RewardShareUpdated(bps);
    }

    // ---------------------------------------------------------------- fondo de recompensas

    /// @dev Cualquiera fondea con `token.safeTransferFrom(cuenta, este contrato, id, monto, "")`. Sólo ToKleanToken
    ///      y un id por transferencia (no hay `onERC1155BatchReceived`: un lote de varios ids revierte).
    function onERC1155Received(address, address from, uint256 id, uint256 amount, bytes calldata)
        external
        returns (bytes4)
    {
        if (msg.sender != address(token)) revert DirectTransferNotAllowed();
        emit FundReceived(from, id, amount);
        return this.onERC1155Received.selector;
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC1155, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
}
