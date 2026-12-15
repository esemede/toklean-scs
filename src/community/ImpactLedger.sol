// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ToKleanToken} from "../token/ToKleanToken.sol";
import {RuleBook} from "./RuleBook.sol";

/// @notice Vista mínima del pasaporte de producto (`CircularProductNFT` v2) que usa el libro de impacto.
/// @dev `status` es el enum `CleanStatus` del pasaporte, codificado como uint8 (`Certified == 1`).
interface IImpactPassport {
    struct Product {
        address manufacturer;
        uint64 manufacturedAt;
        uint96 massGrams;
        uint96 recycledGrams;
        uint8 status;
        uint256 inspiredByIdea;
    }

    function statusOf(uint256 tokenId) external view returns (uint8);
    function manufacturerOf(uint256 tokenId) external view returns (address);
    function getProduct(uint256 tokenId) external view returns (Product memory);
}

/// @title ImpactLedger
/// @notice Libro de puntos de impacto verificados (docs/COMUNIDAD.md §3). Un auditor atesta los puntos de un
///         pasaporte certificado; durante una ventana de impugnación un árbitro puede revocarlos; pasada la ventana,
///         cualquiera la finaliza: los puntos se suman al productor y queda REC reclamable, que el productor retira
///         (modelo pull) con `claimRec` dentro del presupuesto de la ventana de emisión vigente.
/// @dev Reglas:
///      - Los puntos de impacto son intransferibles: no existe ninguna función para moverlos ni restarlos.
///      - Los puntos y la ventana de impugnación usan la versión de reglas vigente al atestar (queda guardada).
///        La tasa de REC por punto usa la versión vigente al finalizar; el presupuesto y la duración de la ventana de
///        emisión, la vigente al reclamar. Así la gobernanza puede recortar la emisión de inmediato.
///      - Modelo pull (H1, H5): `finalize` no llama al token. El REC queda en `recClaimable` y sólo el productor lo
///        reclama, con el gas que él elige; si la emisión está apagada o el presupuesto agotado, nada se pierde: el
///        saldo sigue reclamable (reclamo parcial permitido). Esto acumula una obligación latente de REC mientras la
///        emisión esté apagada con tasa > 0; `contador` debe dimensionarla antes de encender el presupuesto.
///      - Ventana de emisión anclada (H2): se abre en el primer reclamo tras cerrar la anterior y dura el
///        `epochLength` vigente al abrirla (`windowLength`). Cambiar `epochLength` no reabre la ventana en curso, así
///        que nunca se emite más que `epochRecBudget` (vigente al reclamar) dentro de una misma ventana.
///      - El productor es el fabricante del pasaporte (`manufacturer`), que no cambia aunque el NFT se venda.
///      - Re-atestación (H3): tras una impugnación el pasaporte puede volver a atestarse por un atestador que no haya
///        sido impugnado en ese pasaporte, hasta `MAX_CHALLENGES` impugnaciones; una atestación `Final` es definitiva.
///      - Anulación (H6): si el pasaporte deja de estar certificado, cualquiera puede anular su atestación pendiente
///        (`voidAttestation`); no cuenta como impugnación. En `CircularProductNFT` un pasaporte revocado es terminal
///        (no vuelve a `Certified`), así que en la práctica no se vuelve a atestar.
///      Anti-trampa incluido: atestador ≠ fabricante; impugnador ≠ atestador y ≠ fabricante; una atestación viva por
///      pasaporte; tope de puntos por masa reciclada verificable; ventana de impugnación; presupuesto de REC por
///      ventana; límites duros de parámetros en `RuleBook`.
///      PENDIENTE ANTES DE PRODUCCIÓN / ANTES DE USAR LOS PUNTOS PARA VOTO:
///      - H7: restar puntos (y REC aún reclamable) si el pasaporte se revoca por fraude después de finalizar.
///      - H8: tope de puntos por productor y época, bond del comercio que se reduce por disputas perdidas o fraude, y
///        gate de "comercio validado por el comité" (hoy basta la certificación del auditor).
///      Otros pendientes (COMUNIDAD.md §3.5): peso por compradores distintos y antigüedad de cuentas, exclusión de
///      cuentas vinculadas, premio al impugnador que acierta, impugnación abierta a cualquiera (hoy sólo
///      `CHALLENGER_ROLE`) y decaimiento por temporada.
contract ImpactLedger is AccessControl, ReentrancyGuard {
    bytes32 public constant ATTESTER_ROLE = keccak256("ATTESTER_ROLE");
    bytes32 public constant CHALLENGER_ROLE = keccak256("CHALLENGER_ROLE");
    /// @notice Impugnaciones exitosas tras las cuales un pasaporte ya no puede volver a atestarse.
    uint8 public constant MAX_CHALLENGES = 3;
    uint8 internal constant CERTIFIED = 1;

    enum Status {
        None,
        Pending,
        Revoked,
        Final
    }

    /// @dev `attempt`: número de la atestación del pasaporte (1, 2, ...), también en `Attested`.
    ///      `challenges`: impugnaciones exitosas del pasaporte (las anulaciones de `voidAttestation` no cuentan).
    struct Attestation {
        address producer;
        uint64 attestedAt;
        uint32 ruleVersion;
        address attester;
        Status status;
        uint8 attempt;
        uint8 challenges;
        uint256 points;
    }

    ToKleanToken public immutable token;
    IImpactPassport public immutable passports;
    RuleBook public immutable rules;
    uint256 internal immutable REC_ID;

    mapping(uint256 passportId => Attestation) private _attestations;
    /// @notice Atestadores cuya atestación de ese pasaporte fue impugnada: no pueden volver a atestarlo.
    mapping(uint256 passportId => mapping(address attester => bool)) public challengedAttester;
    /// @notice Puntos de impacto finalizados por cuenta (sólo suben, con `finalize`).
    mapping(address account => uint256) public pointsOf;
    /// @notice Puntos finalizados por época y cuenta (época = `block.timestamp / epochLength` vigente al finalizar).
    mapping(uint256 epoch => mapping(address account => uint256)) public pointsInEpoch;
    /// @notice REC (wei) que el productor del pasaporte aún puede reclamar con `claimRec`.
    mapping(uint256 passportId => uint256) public recClaimable;

    /// @notice Inicio, duración y REC emitidos de la ventana de emisión en curso (ver la nota de la cabecera).
    uint64 public windowStart;
    uint64 public windowLength;
    uint128 public windowSpent;

    event Attested(
        uint256 indexed passportId,
        address indexed producer,
        address indexed attester,
        uint256 points,
        uint256 ruleVersion,
        uint256 attempt,
        bytes32 evidenceHash,
        string uri
    );
    event Challenged(
        uint256 indexed passportId, address indexed challenger, bytes32 evidenceHash, string uri
    );
    event Voided(uint256 indexed passportId, address indexed caller);
    event Finalized(
        uint256 indexed passportId,
        address indexed producer,
        uint256 points,
        uint256 recClaimable,
        uint256 epoch,
        uint256 ruleVersion
    );
    event RecClaimed(uint256 indexed passportId, address indexed producer, uint256 amount);

    error ZeroAddress();
    error NotCertified(uint256 passportId);
    error StillCertified(uint256 passportId);
    error SelfAttestation();
    error AlreadyAttested(uint256 passportId);
    error ChallengedAttester();
    error TooManyChallenges(uint256 passportId);
    error ConflictedChallenger();
    error ZeroPoints();
    error PointsAboveCap(uint256 points, uint256 cap);
    error NotPending(uint256 passportId);
    error ChallengeWindowClosed(uint256 passportId);
    error ChallengeWindowOpen(uint256 passportId);
    error NotProducer();
    error NothingToClaim(uint256 passportId);
    error BudgetExhausted();
    error RecMintFailed();

    constructor(ToKleanToken token_, IImpactPassport passports_, RuleBook rules_, address admin) {
        if (
            address(token_) == address(0) || address(passports_) == address(0)
                || address(rules_) == address(0) || admin == address(0)
        ) revert ZeroAddress();
        token = token_;
        passports = passports_;
        rules = rules_;
        REC_ID = token_.REC();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }

    /// @notice Atesta los puntos de impacto de un pasaporte certificado (los calcula el auditor fuera de la cadena
    ///         con la fórmula del documento de la versión vigente; la evidencia va en `evidenceHash`/`uri`).
    /// @dev Se puede volver a atestar un pasaporte cuya atestación quedó `Revoked`, salvo por un atestador ya
    ///      impugnado en él y mientras no acumule `MAX_CHALLENGES` impugnaciones.
    function attest(uint256 passportId, uint256 points, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(ATTESTER_ROLE)
    {
        IImpactPassport.Product memory p = passports.getProduct(passportId);
        if (p.status != CERTIFIED) revert NotCertified(passportId);
        if (p.manufacturer == msg.sender) revert SelfAttestation();
        Attestation storage a = _attestations[passportId];
        Status status = a.status;
        if (status == Status.Pending || status == Status.Final) revert AlreadyAttested(passportId);
        if (a.challenges >= MAX_CHALLENGES) revert TooManyChallenges(passportId);
        if (challengedAttester[passportId][msg.sender]) revert ChallengedAttester();
        if (points == 0) revert ZeroPoints();

        uint256 version = rules.activeVersion();
        // El tope usa la masa reciclada (lotes consumidos on-chain), no la masa declarada por el fabricante (H4).
        uint256 cap = uint256(rules.paramsOf(version).maxPointsPerKg) * p.recycledGrams / 1000;
        if (points > cap) revert PointsAboveCap(points, cap);

        a.producer = p.manufacturer;
        a.attestedAt = uint64(block.timestamp);
        // Seguro: cada versión exige una transacción de gobernanza; 2^32 versiones es inalcanzable.
        // forge-lint: disable-next-line(unsafe-typecast)
        a.ruleVersion = uint32(version);
        a.attester = msg.sender;
        a.status = Status.Pending;
        uint8 attempt = ++a.attempt;
        a.points = points;
        emit Attested(passportId, p.manufacturer, msg.sender, points, version, attempt, evidenceHash, uri);
    }

    /// @notice Revoca una atestación pendiente dentro de su ventana de impugnación (incluye el último segundo).
    /// @dev Ni el atestador ni el productor pueden impugnar (H3): el atestador podría "lavar" su error y el productor
    ///      reabrir el pasaporte a voluntad.
    function challenge(uint256 passportId, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(CHALLENGER_ROLE)
    {
        Attestation storage a = _pending(passportId);
        if (msg.sender == a.attester || msg.sender == a.producer) revert ConflictedChallenger();
        if (block.timestamp > _windowEnd(a)) revert ChallengeWindowClosed(passportId);
        a.status = Status.Revoked;
        ++a.challenges;
        challengedAttester[passportId][a.attester] = true;
        emit Challenged(passportId, msg.sender, evidenceHash, uri);
    }

    /// @notice Anula una atestación pendiente cuyo pasaporte ya no está certificado (H6). Cualquiera puede llamarla.
    /// @dev Pasa a `Revoked` sin contar como impugnación ni marcar al atestador.
    function voidAttestation(uint256 passportId) external {
        Attestation storage a = _pending(passportId);
        if (passports.statusOf(passportId) == CERTIFIED) revert StillCertified(passportId);
        a.status = Status.Revoked;
        emit Voided(passportId, msg.sender);
    }

    /// @notice Finaliza una atestación pendiente cuya ventana ya cerró. Cualquiera puede llamarla.
    /// @dev Acredita los puntos y deja el REC reclamable con la tasa vigente; no llama al token, así quien finaliza
    ///      no puede hacer fallar la emisión del productor (H5). Exige que el pasaporte siga certificado (si no, ver
    ///      `voidAttestation`).
    function finalize(uint256 passportId) external {
        Attestation storage a = _pending(passportId);
        if (block.timestamp <= _windowEnd(a)) revert ChallengeWindowOpen(passportId);
        if (passports.statusOf(passportId) != CERTIFIED) revert NotCertified(passportId);

        address producer = a.producer;
        uint256 points = a.points;
        a.status = Status.Final;

        uint256 version = rules.activeVersion();
        RuleBook.Params memory p = rules.paramsOf(version);
        uint256 epoch = block.timestamp / p.epochLength;
        pointsOf[producer] += points;
        pointsInEpoch[epoch][producer] += points;
        // `recPerPointE18` ya está en unidades mínimas de REC (18 decimales) por punto entero.
        uint256 rec = Math.saturatingMul(points, p.recPerPointE18);
        recClaimable[passportId] = rec;
        emit Finalized(passportId, producer, points, rec, epoch, version);
    }

    /// @notice El productor reclama el REC de un pasaporte finalizado, hasta el presupuesto disponible de la ventana
    ///         de emisión vigente. Lo no emitido sigue reclamable.
    /// @dev El presupuesto se reserva antes de llamar al token: una reentrada desde el receptor ERC-1155 no podría
    ///      superarlo (además de `nonReentrant`). Si el token falla, la transacción revierte entera: la reserva y el
    ///      saldo reclamable vuelven a su estado anterior.
    function claimRec(uint256 passportId) external nonReentrant returns (uint256 amount) {
        if (msg.sender != _attestations[passportId].producer) revert NotProducer();
        uint256 owed = recClaimable[passportId];
        if (owed == 0) revert NothingToClaim(passportId);

        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        uint256 spent = windowSpent;
        if (block.timestamp >= uint256(windowStart) + windowLength) {
            windowStart = uint64(block.timestamp);
            windowLength = p.epochLength;
            spent = 0;
        }
        if (spent >= p.epochRecBudget) revert BudgetExhausted();
        amount = Math.min(owed, p.epochRecBudget - spent);

        // Seguro: `spent + amount <= epochRecBudget`, que es uint128.
        // forge-lint: disable-next-line(unsafe-typecast)
        windowSpent = uint128(spent + amount);
        recClaimable[passportId] = owed - amount;
        try token.mint(msg.sender, REC_ID, amount) {
            emit RecClaimed(passportId, msg.sender, amount);
        } catch {
            revert RecMintFailed();
        }
    }

    /// @notice Atestación de un pasaporte (`status == None` si no tiene).
    function attestationOf(uint256 passportId) external view returns (Attestation memory) {
        return _attestations[passportId];
    }

    function _pending(uint256 passportId) internal view returns (Attestation storage a) {
        a = _attestations[passportId];
        if (a.status != Status.Pending) revert NotPending(passportId);
    }

    function _windowEnd(Attestation storage a) internal view returns (uint256) {
        return uint256(a.attestedAt) + rules.paramsOf(a.ruleVersion).challengeWindow;
    }
}
