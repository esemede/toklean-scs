// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ToKleanToken} from "../token/ToKleanToken.sol";
import {ISellerStatus} from "./interfaces/ISellerStatus.sol";

/// @title P2PEscrow
/// @notice Intercambio entre personas de TKLN por pesos chilenos **simulados**. El contrato retiene los TKLN; el pago en
///         pesos ocurre fuera de la cadena. Sólo para redes de prueba y sin comisión.
/// @dev - **El contrato no puede ver un banco.** Por eso ningún plazo entrega los TKLN una vez declarado el pago: liberar
///        por tiempo premiaría al comprador que miente, y devolver por tiempo, al vendedor que cobró y calla. Costo
///        aceptado: si nadie coopera y ningún árbitro actúa, los TKLN quedan retenidos.
///      - Los TKLN sólo pueden salir hacia el creador de la oferta o las partes de la operación.
///      - Ofertas inmutables: para cambiar el precio se cierra y se crea otra.
///      - Pagos *pull* (`claimable` y `withdraw`): una wallet que rechaza tokens sólo se perjudica a sí misma.
///      - Los datos de cobro y el comprobante se guardan como `keccak256(sal, datos)`; nunca en claro.
///      - Invariante: saldo TKLN = restante de ofertas de venta + operaciones abiertas + `claimable`.
///      - TKLN es el id 1 del token, llamado `TKN` en el contrato desplegado.
contract P2PEscrow is AccessControl, Pausable, ReentrancyGuard {
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant PARAMETERS_ROLE = keccak256("PARAMETERS_ROLE");
    /// @notice Resuelve disputas.
    bytes32 public constant ARBITER_ROLE = keccak256("ARBITER_ROLE");
    /// @notice Resuelve disputas que llevan más de `ESCALATION_DELAY` abiertas. Incompatible con `ARBITER_ROLE`.
    bytes32 public constant ESCALATION_ROLE = keccak256("ESCALATION_ROLE");

    uint32 private constant ESCALATION_DELAY = 14 days;
    /// @dev Tiempo para que ambas partes aporten pruebas antes del primer fallo del árbitro.
    uint32 private constant ARBITER_DELAY = 48 hours;
    /// @dev Margen para que un pago hecho a tiempo no se cancele antes de declararlo.
    uint32 private constant EXPIRY_GRACE = 30 minutes;
    uint32 private constant MIN_PAYMENT_WINDOW = 30 minutes;
    uint32 private constant MAX_PAYMENT_WINDOW = 24 hours;
    uint256 private constant BPS = 10_000;
    uint256 private constant MAX_URI_LENGTH = 256;
    uint256 private constant TKLN = 1;
    /// @dev wei de TKLN por peso, para un precio en milésimas de peso: 10^18 * 10^3.
    uint256 private constant PRICE_SCALE = 1e21;

    ToKleanToken public immutable token;
    ISellerStatus public immutable registry;

    /// @notice Máximo de pesos enteros por operación.
    uint64 public maxClpPerTrade = 200_000;
    /// @notice Máximo de operaciones sin terminar por comprador.
    uint32 public maxOpenTrades = 5;

    enum Side {
        Sell, // el creador vende TKLN y los deposita al crear
        Buy // el creador compra TKLN; quien la toma los deposita
    }

    enum OfferStatus {
        Active,
        Paused,
        Closed
    }

    enum TradeStatus {
        AwaitingPayment,
        Paid,
        Disputed,
        Released,
        Cancelled,
        Resolved
    }

    struct Offer {
        address maker;
        Side side;
        OfferStatus status;
        uint32 paymentWindow; // segundos
        uint128 remaining; // TKLN (wei) por tomar; en ofertas de venta están depositados aquí
        uint96 priceMilli; // milésimas de peso por TKLN entero
        uint64 minClp;
        uint64 maxClp;
        bytes32 payoutCommitment; // datos de cobro del vendedor; 0 en ofertas de compra
    }

    struct Trade {
        address buyer;
        uint64 clp;
        TradeStatus status;
        address seller;
        /// @dev AwaitingPayment y Paid: límite para pagar; Disputed: desde cuándo puede actuar el escalamiento.
        uint64 deadline;
        uint128 tkln;
        uint128 offerId;
        bytes32 payoutCommitment;
        bytes32 receiptCommitment; // 0 hasta `markPaid`
    }

    /// @notice Ofertas y operaciones creadas. Los ids van de 1 a este número.
    uint256 public offerCount;
    uint256 public tradeCount;
    mapping(uint256 offerId => Offer) private _offers;
    mapping(uint256 tradeId => Trade) private _trades;

    /// @notice TKLN por retirar de cada cuenta.
    mapping(address account => uint256) public claimable;
    /// @notice Operaciones sin terminar (`AwaitingPayment`, `Paid` o `Disputed`) de cada comprador. Declarar un pago no
    ///         libera el cupo: si lo hiciera, una wallet podría retener ofertas enteras sin pagar.
    mapping(address buyer => uint256) public openTrades;
    /// @notice Desde cuándo puede resolver una cuenta nombrada árbitro o escalamiento después del despliegue.
    mapping(address account => uint256) public rulesFrom;

    /// @dev Los eventos dicen qué cambió; el detalle se lee con `getOffer` y `getTrade`.
    event OfferCreated(uint256 indexed offerId, address indexed maker, Side side, uint256 amount);
    event OfferStatusChanged(uint256 indexed offerId, OfferStatus status);
    /// @dev También cambia `remaining` de la oferta.
    event TradeOpened(
        uint256 indexed tradeId, uint256 indexed offerId, address indexed buyer, address seller, uint256 tkln
    );
    /// @dev Con `Cancelled` también cambia `remaining` si la oferta sigue abierta.
    event TradeStatusChanged(uint256 indexed tradeId, TradeStatus status, address indexed by);
    /// @dev Acompaña al `TradeStatusChanged` con `Resolved`.
    event DisputeResolved(uint256 indexed tradeId, uint256 buyerBps, string rulingURI);
    event Withdrawn(address indexed account, uint256 amount);
    event LimitsUpdated(uint64 maxClpPerTrade, uint32 maxOpenTrades);

    error MainnetNotAllowed(uint256 chainId);
    error ZeroAddress();
    error ZeroAmount();
    error InvalidLimits();
    error InvalidWindow();
    error InvalidCommitment();
    error InvalidUri();
    error InvalidBps();
    error UnknownOffer();
    error UnknownTrade();
    error AccountSuspended();
    error OfferNotAvailable();
    error InsufficientOffer();
    error UnexpectedAmount();
    error SelfTrade();
    error TooManyOpenTrades();
    error InvalidTradeStatus();
    error TooEarly();
    error NotMaker();
    error NotBuyer();
    error NotSeller();
    error NotParty();
    error ArbiterIsParty();
    error RoleConflict();
    error NothingToWithdraw();
    error DirectTransferNotAllowed();

    constructor(
        ToKleanToken token_,
        ISellerStatus registry_,
        address admin,
        address arbiter,
        address escalation
    ) {
        // Lista de permitidas, no de prohibidas: Sepolia y la red local de Foundry.
        if (block.chainid != 11155111 && block.chainid != 31337) revert MainnetNotAllowed(block.chainid);
        if (
            address(token_) == address(0) || address(registry_) == address(0) || admin == address(0)
                || arbiter == address(0) || escalation == address(0)
        ) revert ZeroAddress();
        if (admin == arbiter || admin == escalation || arbiter == escalation) revert RoleConflict();
        token = token_;
        registry = registry_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
        _grantRole(PARAMETERS_ROLE, admin);
        // Sin pasar por la espera de `_grantRole`: todavía no hay disputas.
        super._grantRole(ARBITER_ROLE, arbiter);
        super._grantRole(ESCALATION_ROLE, escalation);
    }

    // ================================================================== ofertas

    /// @notice Crea una oferta. La de venta deposita `amount` (requiere `setApprovalForAll` en el token) y fija el
    ///         compromiso de los datos de cobro; la de compra no deposita y lleva `payoutCommitment` en cero.
    /// @param amount TKLN (wei) que se ofrecen o se buscan.
    /// @param priceMilli Milésimas de peso por TKLN entero.
    /// @param minClp Pesos enteros mínimos por operación.
    /// @param maxClp Pesos enteros máximos por operación.
    /// @param paymentWindow Segundos para declarar el pago: 30 minutos a 24 horas.
    function createOffer(
        Side side,
        uint128 amount,
        uint96 priceMilli,
        uint64 minClp,
        uint64 maxClp,
        uint32 paymentWindow,
        bytes32 payoutCommitment
    ) external whenNotPaused nonReentrant returns (uint256 offerId) {
        _requireNotSuspended(msg.sender);
        if (amount == 0 || priceMilli == 0) revert ZeroAmount();
        if (minClp == 0 || minClp > maxClp || maxClp > maxClpPerTrade) revert InvalidLimits();
        if (paymentWindow < MIN_PAYMENT_WINDOW || paymentWindow > MAX_PAYMENT_WINDOW) revert InvalidWindow();
        if ((side == Side.Sell) != (payoutCommitment != 0)) revert InvalidCommitment();

        offerId = ++offerCount;
        Offer storage o = _offers[offerId]; // `status` queda en Active
        (o.maker, o.side, o.paymentWindow) = (msg.sender, side, paymentWindow);
        (o.remaining, o.priceMilli) = (amount, priceMilli);
        (o.minClp, o.maxClp) = (minClp, maxClp);
        o.payoutCommitment = payoutCommitment;
        emit OfferCreated(offerId, msg.sender, side, amount);
        if (side == Side.Sell) _deposit(amount);
    }

    /// @notice Pausa o reanuda una oferta propia.
    function setOfferPaused(uint256 offerId, bool paused_) external {
        Offer storage o = _openOffer(offerId);
        OfferStatus status = paused_ ? OfferStatus.Paused : OfferStatus.Active;
        o.status = status;
        emit OfferStatusChanged(offerId, status);
    }

    /// @notice Cierra una oferta propia para siempre. Acredita los TKLN no tomados; las operaciones abiertas siguen.
    function closeOffer(uint256 offerId) external {
        Offer storage o = _openOffer(offerId);
        o.status = OfferStatus.Closed;
        if (o.side == Side.Sell) claimable[msg.sender] += o.remaining;
        o.remaining = 0;
        emit OfferStatusChanged(offerId, OfferStatus.Closed);
    }

    /// @notice Toma parte de una oferta por `clp` pesos enteros. Los TKLN se calculan con el precio de la oferta,
    ///         redondeando hacia abajo. En una oferta de compra, quien la toma es el vendedor: deposita su parte y fija
    ///         el compromiso de sus datos de cobro; en una de venta, `payoutCommitment` va en cero.
    /// @param expectedTkln TKLN (wei) que quien firma vio en pantalla. Si no es el monto exacto, revierte: protege de una
    ///        reorganización que asigne el mismo id a otra oferta.
    function takeOffer(uint256 offerId, uint64 clp, uint256 expectedTkln, bytes32 payoutCommitment)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 tradeId)
    {
        Offer storage o = _offer(offerId);
        address maker = o.maker;
        if (o.status != OfferStatus.Active) revert OfferNotAvailable();
        if (maker == msg.sender) revert SelfTrade();
        _requireNotSuspended(maker);
        _requireNotSuspended(msg.sender);
        if (clp < o.minClp || clp > o.maxClp || clp > maxClpPerTrade) revert InvalidLimits();

        uint256 tkln = uint256(clp) * PRICE_SCALE / o.priceMilli;
        if (tkln == 0) revert ZeroAmount();
        if (tkln != expectedTkln) revert UnexpectedAmount();
        if (tkln > o.remaining) revert InsufficientOffer();

        bool takerSells = o.side == Side.Buy;
        if (takerSells != (payoutCommitment != 0)) revert InvalidCommitment();
        if (!takerSells) payoutCommitment = o.payoutCommitment;
        (address buyer, address seller) = takerSells ? (maker, msg.sender) : (msg.sender, maker);
        if (openTrades[buyer] >= maxOpenTrades) revert TooManyOpenTrades();
        ++openTrades[buyer];

        // `tkln` no supera `remaining`, que es uint128
        o.remaining -= uint128(tkln);
        tradeId = ++tradeCount;
        Trade storage t = _trades[tradeId]; // `status` queda en AwaitingPayment
        (t.buyer, t.clp) = (buyer, clp);
        (t.seller, t.deadline) = (seller, uint64(block.timestamp + o.paymentWindow));
        (t.tkln, t.offerId) = (uint128(tkln), uint128(offerId));
        t.payoutCommitment = payoutCommitment;
        emit TradeOpened(tradeId, offerId, buyer, seller, tkln);
        if (takerSells) _deposit(tkln);
    }

    // ================================================================== operaciones

    /// @notice El comprador declara que pagó. No mueve TKLN. Vale después del plazo si nadie canceló.
    function markPaid(uint256 tradeId, bytes32 receiptCommitment) external {
        Trade storage t = _buyerTrade(tradeId);
        if (t.status != TradeStatus.AwaitingPayment) revert InvalidTradeStatus();
        if (receiptCommitment == 0) revert InvalidCommitment();
        _moveTo(tradeId, t, TradeStatus.Paid);
        t.receiptCommitment = receiptCommitment;
    }

    /// @notice El vendedor confirma que recibió el pago: todos los TKLN se acreditan al comprador.
    function release(uint256 tradeId) external {
        Trade storage t = _trade(tradeId);
        if (t.seller != msg.sender) revert NotSeller();
        _moveTo(tradeId, t, TradeStatus.Released);
        claimable[t.buyer] += t.tkln;
    }

    /// @notice El comprador desiste mientras la operación no haya terminado.
    function cancelTrade(uint256 tradeId) external {
        _cancel(tradeId, _buyerTrade(tradeId));
    }

    /// @notice Cualquiera cancela una operación sin pago declarado, 30 minutos después de vencer el plazo.
    function cancelExpired(uint256 tradeId) external {
        Trade storage t = _trade(tradeId);
        if (t.status != TradeStatus.AwaitingPayment) revert InvalidTradeStatus();
        if (block.timestamp < uint256(t.deadline) + EXPIRY_GRACE) revert TooEarly();
        _cancel(tradeId, t);
    }

    /// @notice Cualquiera de las partes disputa una operación `Paid`. El relato va al canal privado, no aquí.
    function openDispute(uint256 tradeId) external {
        Trade storage t = _trade(tradeId);
        if (msg.sender != t.buyer && msg.sender != t.seller) revert NotParty();
        if (t.status != TradeStatus.Paid) revert InvalidTradeStatus();
        _moveTo(tradeId, t, TradeStatus.Disputed);
        t.deadline = uint64(block.timestamp + ESCALATION_DELAY);
    }

    /// @notice El árbitro reparte los TKLN: `buyerBps` (0 a 10.000) al comprador y el resto al vendedor. Puede
    ///         hacerlo desde las 48 horas de la disputa; `ESCALATION_ROLE`, desde los 14 días. Una cuenta nombrada después
    ///         del despliegue espera además 14 días, para que el admin no pueda decidir una disputa cambiando roles.
    /// @param rulingURI Referencia pública del acta, sin datos personales.
    function resolve(uint256 tradeId, uint256 buyerBps, string calldata rulingURI) external {
        Trade storage t = _trade(tradeId);
        bool escalated = hasRole(ESCALATION_ROLE, msg.sender);
        if (!escalated) _checkRole(ARBITER_ROLE);
        if (t.status != TradeStatus.Disputed) revert InvalidTradeStatus();
        if (msg.sender == t.buyer || msg.sender == t.seller) revert ArbiterIsParty();
        uint256 wait = escalated ? 0 : ESCALATION_DELAY - ARBITER_DELAY;
        if (block.timestamp + wait < t.deadline || block.timestamp < rulesFrom[msg.sender]) {
            revert TooEarly();
        }
        if (buyerBps > BPS) revert InvalidBps();
        uint256 len = bytes(rulingURI).length;
        if (len == 0 || len > MAX_URI_LENGTH) revert InvalidUri();

        _moveTo(tradeId, t, TradeStatus.Resolved);
        uint256 tkln = t.tkln;
        uint256 toBuyer = tkln * buyerBps / BPS;
        claimable[t.buyer] += toBuyer;
        claimable[t.seller] += tkln - toBuyer;
        emit DisputeResolved(tradeId, buyerBps, rulingURI);
    }

    /// @notice Envía a `account` sus TKLN acreditados. Lo puede ejecutar cualquiera; siempre van a su dueño.
    function withdraw(address account) external nonReentrant {
        uint256 amount = claimable[account];
        if (amount == 0) revert NothingToWithdraw();
        claimable[account] = 0;
        emit Withdrawn(account, amount);
        token.safeTransferFrom(address(this), account, TKLN, amount, "");
    }

    // ================================================================== administración

    /// @notice Cambia los límites de las operaciones nuevas. Ninguno puede ser cero: para detener está la pausa.
    function setLimits(uint64 maxClpPerTrade_, uint32 maxOpenTrades_) external onlyRole(PARAMETERS_ROLE) {
        if (maxClpPerTrade_ == 0 || maxOpenTrades_ == 0) revert InvalidLimits();
        maxClpPerTrade = maxClpPerTrade_;
        maxOpenTrades = maxOpenTrades_;
        emit LimitsUpdated(maxClpPerTrade_, maxOpenTrades_);
    }

    /// @notice Bloquea sólo crear y tomar ofertas.
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ================================================================== vistas

    function getOffer(uint256 offerId) external view returns (Offer memory) {
        return _offer(offerId);
    }

    function getTrade(uint256 tradeId) external view returns (Trade memory) {
        return _trade(tradeId);
    }

    // ================================================================== internos

    /// @dev El monto vuelve a estar disponible si la oferta sigue abierta. Los TKLN vuelven con él en una de venta; en una
    ///      de compra, o si está cerrada, al saldo por retirar del vendedor.
    function _cancel(uint256 tradeId, Trade storage t) private {
        _moveTo(tradeId, t, TradeStatus.Cancelled);
        Offer storage o = _offers[t.offerId];
        uint128 tkln = t.tkln;
        bool open = o.status != OfferStatus.Closed;
        if (open) o.remaining += tkln;
        if (!open || o.side == Side.Buy) claimable[t.seller] += tkln;
    }

    /// @dev Saca la operación de un estado abierto (revierte si ya terminó). El cupo del comprador se libera
    ///      sólo al terminar.
    function _moveTo(uint256 tradeId, Trade storage t, TradeStatus next) private {
        TradeStatus current = t.status;
        if (current > TradeStatus.Disputed) revert InvalidTradeStatus();
        if (next > TradeStatus.Disputed) --openTrades[t.buyer];
        t.status = next;
        emit TradeStatusChanged(tradeId, next, msg.sender);
    }

    function _deposit(uint256 amount) private {
        token.safeTransferFrom(msg.sender, address(this), TKLN, amount, "");
    }

    function _requireNotSuspended(address account) private view {
        if (!registry.isApproved(account)) revert AccountSuspended();
    }

    function _offer(uint256 offerId) private view returns (Offer storage o) {
        o = _offers[offerId];
        if (o.maker == address(0)) revert UnknownOffer();
    }

    /// @dev Oferta de quien llama y no cerrada.
    function _openOffer(uint256 offerId) private view returns (Offer storage o) {
        o = _offer(offerId);
        if (o.maker != msg.sender) revert NotMaker();
        if (o.status == OfferStatus.Closed) revert OfferNotAvailable();
    }

    function _trade(uint256 tradeId) private view returns (Trade storage t) {
        t = _trades[tradeId];
        if (t.buyer == address(0)) revert UnknownTrade();
    }

    function _buyerTrade(uint256 tradeId) private view returns (Trade storage t) {
        t = _trade(tradeId);
        if (t.buyer != msg.sender) revert NotBuyer();
    }

    /// @dev Una cuenta no puede ser árbitro y escalamiento a la vez: se revisaría a sí misma. Quien recibe uno de los dos
    ///      roles espera `ESCALATION_DELAY` antes de resolver.
    function _grantRole(bytes32 role, address account) internal override returns (bool) {
        if (role == ARBITER_ROLE || role == ESCALATION_ROLE) {
            if (hasRole(ARBITER_ROLE, account) || hasRole(ESCALATION_ROLE, account)) revert RoleConflict();
            rulesFrom[account] = block.timestamp + ESCALATION_DELAY;
        }
        return super._grantRole(role, account);
    }

    // ---------------------------------------------------------------- recepción de tokens

    /// @dev Sólo acepta los TKLN que este contrato trae al depositar; así el saldo siempre coincide con lo adeudado.
    ///      No hay `onERC1155BatchReceived`: un lote revierte.
    function onERC1155Received(address operator, address, uint256 id, uint256, bytes calldata)
        external
        view
        returns (bytes4)
    {
        if (msg.sender != address(token) || operator != address(this) || id != TKLN) {
            revert DirectTransferNotAllowed();
        }
        return this.onERC1155Received.selector;
    }
}
