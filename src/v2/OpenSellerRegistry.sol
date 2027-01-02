// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

/// @title OpenSellerRegistry
/// @notice Registro de vendedores de la compraventa: cualquier wallet vende sin postular ni ser aprobada. Guarda el
///         perfil opcional, las ventas y valoraciones, y las suspensiones con motivo.
/// @dev Reemplaza a `ToKleanMerchantRegistry` sin tocar los contratos que lo consultan: conserva las firmas que usan
///      `ToKleanCatalogV2` y `ProductImpact` (`isApproved`) y `ToKleanMarketplace` (`recordSale`, `recordRating`), y la
///      forma de `getMerchant`. Aquí "aprobado" sólo significa "no suspendido": no es una verificación de la wallet.
///
///      Una wallet suspendida puede volver con otra dirección: sin identidad no se puede impedir.
contract OpenSellerRegistry is AccessControl {
    /// @notice Suspende y reintegra wallets (moderación).
    bytes32 public constant MERCHANT_ADMIN_ROLE = keccak256("MERCHANT_ADMIN_ROLE");
    /// @notice Marketplaces autorizados a registrar ventas y valoraciones.
    bytes32 public constant MARKETPLACE_ROLE = keccak256("MARKETPLACE_ROLE");

    uint256 public constant MAX_URI_LENGTH = 256;

    /// @dev Mismos valores que en la V1. Las vistas sólo devuelven `Approved` (2) o `Suspended` (4).
    enum Status {
        None,
        Pending,
        Approved,
        Rejected,
        Suspended
    }

    struct Merchant {
        Status status;
        uint32 completedSales;
        uint32 ratingCount;
        uint64 ratingSum;
        uint64 since; // primer perfil o primera venta; 0 = sin actividad
        bytes32 profileHash; // keccak256 de la URI; 0 = sin perfil
    }

    /// @dev En el almacenamiento `status` es `None` (no suspendida) o `Suspended`.
    mapping(address account => Merchant) private _merchants;

    /// @dev Perfil creado o cambiado. Conserva el nombre y la firma de la V1, que el índice ya lee; no hay postulación.
    event MerchantApplied(address indexed merchant, string profileURI);
    /// @dev La V1 no llevaba `reasonURI`: el topic es distinto.
    event MerchantSuspended(address indexed merchant, bool suspended, address indexed by, string reasonURI);
    event SaleRecorded(address indexed merchant, uint32 completedSales);
    event Rated(address indexed merchant, uint8 score);

    error ZeroAddress();
    error InvalidUri();
    error InvalidScore(uint8 score);
    error AccountSuspended(address account);
    error NotSuspended(address account);
    error SelfReview();

    constructor(address admin) {
        if (admin == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MERCHANT_ADMIN_ROLE, admin);
    }

    // ------------------------------------------------------------------ vendedor

    /// @notice Crea o cambia el perfil público. Es opcional: no hace falta para vender.
    function updateProfile(string calldata profileURI) external {
        Merchant storage m = _merchants[msg.sender];
        if (m.status == Status.Suspended) revert AccountSuspended(msg.sender);
        _checkUri(profileURI);
        if (m.since == 0) m.since = uint64(block.timestamp);
        m.profileHash = keccak256(bytes(profileURI));
        emit MerchantApplied(msg.sender, profileURI);
    }

    // ------------------------------------------------------------------ moderación

    /// @notice Suspende o reintegra una wallet, siempre con motivo. Impide publicar y comprarle; sus pedidos abiertos
    ///         y retiros siguen su curso.
    /// @param reasonURI Referencia pública del motivo, sin datos personales.
    /// @dev Nadie decide sobre su propia wallet: un moderador suspendido no puede reintegrarse.
    function setSuspended(address account, bool suspended, string calldata reasonURI)
        external
        onlyRole(MERCHANT_ADMIN_ROLE)
    {
        if (account == msg.sender) revert SelfReview();
        _checkUri(reasonURI);
        Merchant storage m = _merchants[account];
        if (suspended) {
            if (m.status == Status.Suspended) revert AccountSuspended(account);
            m.status = Status.Suspended;
        } else {
            if (m.status != Status.Suspended) revert NotSuspended(account);
            m.status = Status.None;
        }
        emit MerchantSuspended(account, suspended, msg.sender, reasonURI);
    }

    // ------------------------------------------------------------------ marketplace

    function recordSale(address account) external onlyRole(MARKETPLACE_ROLE) {
        Merchant storage m = _merchants[account];
        if (m.since == 0) m.since = uint64(block.timestamp);
        emit SaleRecorded(account, ++m.completedSales);
    }

    function recordRating(address account, uint8 score) external onlyRole(MARKETPLACE_ROLE) {
        if (score < 1 || score > 5) revert InvalidScore(score);
        Merchant storage m = _merchants[account];
        m.ratingSum += score;
        m.ratingCount += 1;
        emit Rated(account, score);
    }

    // ------------------------------------------------------------------ vistas

    /// @notice La wallet puede vender: no está suspendida.
    function isApproved(address account) external view returns (bool) {
        return _merchants[account].status != Status.Suspended;
    }

    function getMerchant(address account) external view returns (Merchant memory m) {
        m = _merchants[account];
        if (m.status == Status.None) m.status = Status.Approved;
    }

    /// @notice Promedio de valoraciones multiplicado por 100 (450 = 4,5 estrellas); 0 sin valoraciones.
    /// @dev Se puede inflar con wallets propias: la web no lo muestra como puntaje (ver design.md, decisión 8).
    function ratingOf(address account) external view returns (uint256 average100, uint256 count) {
        Merchant storage m = _merchants[account];
        count = m.ratingCount;
        average100 = count == 0 ? 0 : uint256(m.ratingSum) * 100 / count;
    }

    function _checkUri(string calldata uri) private pure {
        uint256 len = bytes(uri).length;
        if (len == 0 || len > MAX_URI_LENGTH) revert InvalidUri();
    }
}
