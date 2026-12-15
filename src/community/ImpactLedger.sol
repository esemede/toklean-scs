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
///         cualquiera la finaliza y los puntos se suman al productor. Después el productor convierte esos puntos en
///         REC (modelo pull) con `claimRec`, a la tasa y dentro del presupuesto vigentes AL RECLAMAR.
/// @dev Reglas:
///      - Los puntos de impacto son intransferibles: no existe ninguna función para moverlos ni restarlos.
///      - Los puntos y la ventana de impugnación usan la versión de reglas vigente al atestar (queda guardada y se
///        emite en `Finalized`). La tasa de REC por punto, el presupuesto, el tope por productor y la duración de la
///        ventana de emisión usan la versión vigente al reclamar.
///      - Sin deuda latente de REC (N5): `finalize` no fija REC; sólo deja `pointsUnclaimed`. Si la gobernanza
///        recorta o apaga la tasa, los puntos pendientes se convierten a la tasa nueva (o no se convierten mientras
///        sea 0). Invariante: `pointsUnclaimed[id]` + puntos ya convertidos = puntos acreditados del pasaporte.
///      - Modelo pull (H1, H5): `finalize` no llama al token. Sólo el productor reclama, eligiendo el destino `to`
///        (N7) y el gas; si el presupuesto no alcanza, convierte la parte que cabe (redondeo hacia abajo) y el resto
///        queda pendiente.
///      - Ventana de emisión anclada (H2): se abre en el primer reclamo tras cerrar la anterior y dura el
///        `epochLength` vigente al abrirla (`windowLength`). Nunca se emite más que `epochRecBudget` (vigente al
///        reclamar) dentro de una ventana, ni más que `epochRecBudget × producerCapBps / 10.000` a un mismo productor
///        (N6, `spentByProducer`, indexado por `windowStart`, así que se reinicia al abrir ventana). Al abrirla se
///        emite `WindowOpened(start, length)` (A7).
///        En una ventana ya abierta (A6) rigen el presupuesto y el tope por productor VIGENTES al reclamar, pero con
///        la duración con que se abrió: si la gobernanza sube el tope a mitad de ventana, un productor puede cobrar
///        la diferencia antes de que cierre; si lo baja, la resta satura y no queda margen.
///        Frontera de ventana (A5): la ventana es fija, no deslizante, así que un productor puede cobrar su tope al
///        final de una ventana y otra vez al comienzo de la siguiente (hasta 2× el tope en segundos). Es aceptado:
///        el presupuesto por ventana sigue acotando el total.
///      - El productor es el fabricante del pasaporte (`manufacturer`), que no cambia aunque el NFT se venda.
///      - Separación de funciones (N1, H3): nadie puede tener a la vez `ATTESTER_ROLE` y `CHALLENGER_ROLE` al actuar
///        (el contrato lo comprueba en cada llamada); quien impugnó un pasaporte no puede atestarlo después, aunque
///        haya perdido el rol de impugnador; atestador ≠ fabricante; impugnador ≠ atestador y ≠ fabricante.
///        LÍMITE CONOCIDO: si el atestador es además `VERIFIER_ROLE` del pasaporte, puede anular su propia atestación
///        revocando el pasaporte (y luego `voidAttestation`). Es una cuestión de custodia de roles (agente `wallets`,
///        docs/WALLETS.md): esas cuentas deben ser distintas; el contrato no ve los roles del pasaporte.
///      - Re-atestación (H3): tras una impugnación el pasaporte puede volver a atestarse por un atestador que no haya
///        sido impugnado en ese pasaporte, hasta `MAX_CHALLENGES` impugnaciones; una atestación `Final` es definitiva.
///      - Apelación (N2): un impugnador no puede censurar para siempre. `DEFAULT_ADMIN_ROLE` (en producción, detrás
///        del Timelock y de la decisión del comité, como proceso de gobernanza con evidencia pública) puede reiniciar
///        los cupos de impugnación de un pasaporte `Revoked` (`resetChallenges`) y rehabilitar a un atestador en un
///        pasaporte (`pardon`). Ambos emiten evento.
///      - Anulación (H6, N3): cualquiera puede anular una atestación pendiente si el pasaporte dejó de estar
///        certificado o si el atestador perdió `ATTESTER_ROLE`; no cuenta como impugnación. `finalize` exige que el
///        atestador conserve el rol: revocárselo a un atestador comprometido neutraliza sus atestaciones pendientes.
///      - Freno de emergencia (N10): no hay pausa propia. El freno es publicar en `RuleBook` una versión con
///        presupuesto 0 (con la demora del Timelock en producción) o pausar `ToKleanToken` (bloquea la emisión).
///        Una pausa propia queda PENDIENTE ANTES DE PRODUCCIÓN.
///      PENDIENTE ANTES DE PRODUCCIÓN / ANTES DE USAR LOS PUNTOS PARA VOTO:
///      - H7: restar puntos (y puntos aún no convertidos) si el pasaporte se revoca por fraude después de finalizar.
///      - H8: tope de puntos por productor y época (con una época anclada global, no `block.timestamp / epochLength`,
///        que colisiona al cambiar la duración; ver N4), bond del comercio que se reduce por disputas perdidas o
///        fraude, y gate de "comercio validado por el comité" (hoy basta la certificación del auditor).
///      Otros pendientes (COMUNIDAD.md §3.5): peso por compradores distintos y antigüedad de cuentas, exclusión de
///      cuentas vinculadas, premio al impugnador que acierta, impugnación abierta a cualquiera (hoy sólo
///      `CHALLENGER_ROLE`) y decaimiento por temporada.
contract ImpactLedger is AccessControl, ReentrancyGuard {
    bytes32 public constant ATTESTER_ROLE = keccak256("ATTESTER_ROLE");
    bytes32 public constant CHALLENGER_ROLE = keccak256("CHALLENGER_ROLE");
    /// @notice Impugnaciones exitosas tras las cuales un pasaporte ya no puede volver a atestarse (salvo apelación).
    uint8 public constant MAX_CHALLENGES = 3;
    uint8 internal constant CERTIFIED = 1;
    uint256 internal constant BPS = 10_000;

    enum Status {
        None,
        Pending,
        Revoked,
        Final
    }

    /// @dev `attempt`: número de la atestación del pasaporte (1, 2, ...), también en los eventos. Es uint16 (A2): con
    ///      uint8 los ciclos atestar/anular o la apelación podían llevarlo a 256 y bloquear el pasaporte para
    ///      siempre (desborde aritmético en `attest`). Cabe en el slot de `attester`/`status`/`challenges` (24 B).
    ///      `challenges`: impugnaciones exitosas del pasaporte (las anulaciones de `voidAttestation` no cuentan).
    struct Attestation {
        address producer;
        uint64 attestedAt;
        uint32 ruleVersion;
        address attester;
        Status status;
        uint16 attempt;
        uint8 challenges;
        uint256 points;
    }

    ToKleanToken public immutable token;
    IImpactPassport public immutable passports;
    RuleBook public immutable rules;
    uint256 internal immutable REC_ID;

    mapping(uint256 passportId => Attestation) private _attestations;
    /// @notice Atestadores cuya atestación de ese pasaporte fue impugnada: no pueden volver a atestarlo (salvo
    ///         `pardon`).
    mapping(uint256 passportId => mapping(address attester => bool)) public challengedAttester;
    /// @notice Cuentas que impugnaron ese pasaporte: no pueden atestarlo después (N1).
    mapping(uint256 passportId => mapping(address challenger => bool)) public challengedBy;
    /// @notice Puntos de impacto finalizados por cuenta (sólo suben, con `finalize`).
    mapping(address account => uint256) public pointsOf;
    /// @notice Puntos finalizados del pasaporte aún no convertidos en REC.
    mapping(uint256 passportId => uint256) public pointsUnclaimed;
    /// @notice REC (wei) emitidos a cada productor en la ventana que empezó en `windowStart`.
    mapping(uint256 windowStart => mapping(address producer => uint256)) public spentByProducer;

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
        uint256 indexed passportId,
        address indexed challenger,
        address indexed attester,
        uint256 attempt,
        bytes32 evidenceHash,
        string uri
    );
    event Voided(
        uint256 indexed passportId, address indexed caller, address indexed attester, uint256 attempt
    );
    event Finalized(
        uint256 indexed passportId,
        address indexed producer,
        uint256 points,
        uint256 ruleVersion,
        uint256 timestamp
    );
    event RecClaimed(
        uint256 indexed passportId,
        address indexed producer,
        address indexed to,
        uint256 pointsConverted,
        uint256 recMinted,
        uint256 pointsRemaining
    );
    /// @notice Se abrió una ventana de emisión de REC (A7): empieza en `start` y dura `length` segundos.
    event WindowOpened(uint64 start, uint64 length);
    event ChallengesReset(uint256 indexed passportId, address indexed admin);
    event Pardoned(uint256 indexed passportId, address indexed attester, address indexed admin);

    error ZeroAddress();
    error NotCertified(uint256 passportId);
    error StillCertified(uint256 passportId);
    error SelfAttestation();
    error AlreadyAttested(uint256 passportId);
    error ChallengedAttester();
    error TooManyChallenges(uint256 passportId);
    error ConflictedChallenger();
    error AttesterIsChallenger();
    error ChallengerIsAttester();
    error FormerChallenger();
    error AttesterRevoked(uint256 passportId);
    error NotRevoked(uint256 passportId);
    error NotChallenged();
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
    ///      impugnado en él, por quien lo impugnó, o si acumula `MAX_CHALLENGES` impugnaciones.
    function attest(uint256 passportId, uint256 points, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(ATTESTER_ROLE)
    {
        if (hasRole(CHALLENGER_ROLE, msg.sender)) revert AttesterIsChallenger();
        if (challengedBy[passportId][msg.sender]) revert FormerChallenger();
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
        uint16 attempt = ++a.attempt;
        a.points = points;
        emit Attested(passportId, p.manufacturer, msg.sender, points, version, attempt, evidenceHash, uri);
    }

    /// @notice Revoca una atestación pendiente dentro de su ventana de impugnación (incluye el último segundo).
    /// @dev Ni el atestador ni el productor ni una cuenta con `ATTESTER_ROLE` pueden impugnar (H3, N1): el atestador
    ///      podría "lavar" su error, el productor reabrir el pasaporte a voluntad y un atestador-impugnador
    ///      sustituir una atestación ajena por la suya.
    function challenge(uint256 passportId, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(CHALLENGER_ROLE)
    {
        if (hasRole(ATTESTER_ROLE, msg.sender)) revert ChallengerIsAttester();
        Attestation storage a = _pending(passportId);
        address attester = a.attester;
        if (msg.sender == attester || msg.sender == a.producer) revert ConflictedChallenger();
        if (block.timestamp > _windowEnd(a)) revert ChallengeWindowClosed(passportId);
        a.status = Status.Revoked;
        ++a.challenges;
        challengedAttester[passportId][attester] = true;
        challengedBy[passportId][msg.sender] = true;
        emit Challenged(passportId, msg.sender, attester, a.attempt, evidenceHash, uri);
    }

    /// @notice Anula una atestación pendiente si el pasaporte ya no está certificado (H6) o si su atestador perdió
    ///         `ATTESTER_ROLE` (N3). Cualquiera puede llamarla.
    /// @dev Pasa a `Revoked` sin contar como impugnación ni marcar al atestador. `StillCertified` = el pasaporte
    ///      sigue certificado y el atestador conserva el rol: no hay motivo para anular.
    function voidAttestation(uint256 passportId) external {
        Attestation storage a = _pending(passportId);
        address attester = a.attester;
        if (passports.statusOf(passportId) == CERTIFIED && hasRole(ATTESTER_ROLE, attester)) {
            revert StillCertified(passportId);
        }
        a.status = Status.Revoked;
        emit Voided(passportId, msg.sender, attester, a.attempt);
    }

    /// @notice Finaliza una atestación pendiente cuya ventana ya cerró. Cualquiera puede llamarla.
    /// @dev Sólo acredita puntos y los deja pendientes de convertir en REC; no llama al token (H5). Exige que el
    ///      pasaporte siga certificado y que el atestador conserve `ATTESTER_ROLE` (si no, ver `voidAttestation`).
    ///      `Finalized` lleva la versión de reglas con que se atestó y el timestamp del bloque: el backend deriva
    ///      las épocas de él (N4).
    function finalize(uint256 passportId) external {
        Attestation storage a = _pending(passportId);
        if (block.timestamp <= _windowEnd(a)) revert ChallengeWindowOpen(passportId);
        if (passports.statusOf(passportId) != CERTIFIED) revert NotCertified(passportId);
        if (!hasRole(ATTESTER_ROLE, a.attester)) revert AttesterRevoked(passportId);

        address producer = a.producer;
        uint256 points = a.points;
        a.status = Status.Final;
        pointsOf[producer] += points;
        pointsUnclaimed[passportId] = points;
        emit Finalized(passportId, producer, points, a.ruleVersion, block.timestamp);
    }

    /// @notice El productor convierte en REC los puntos pendientes de un pasaporte finalizado, con la tasa vigente
    ///         y hasta lo que permitan el presupuesto de la ventana y su tope por productor. Lo no convertido queda
    ///         pendiente. El REC se emite a `to` (lo elige el productor, p. ej. si su cuenta es un contrato sin
    ///         receptor ERC-1155).
    ///         Si la ventana anterior cerró, abre una nueva con el `epochLength` vigente y emite `WindowOpened`;
    ///         dentro de una ventana abierta rigen el presupuesto y el tope por productor vigentes (A6).
    /// @dev Revierte `BudgetExhausted` si no cabe ni un punto (presupuesto o tope agotados, o tasa 0). La reserva se
    ///      escribe antes de llamar al token: una reentrada no podría superarla (además de `nonReentrant`). Si el
    ///      token falla, la transacción revierte entera.
    /// @return points Puntos convertidos.
    /// @return rec REC emitidos (wei) = `points × recPerPointE18`.
    function claimRec(uint256 passportId, address to)
        external
        nonReentrant
        returns (uint256 points, uint256 rec)
    {
        if (msg.sender != _attestations[passportId].producer) revert NotProducer();
        if (to == address(0)) revert ZeroAddress();
        uint256 pending = pointsUnclaimed[passportId];
        if (pending == 0) revert NothingToClaim(passportId);

        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        uint256 spent = windowSpent;
        uint256 start = windowStart;
        if (block.timestamp >= start + windowLength) {
            start = block.timestamp;
            windowStart = uint64(block.timestamp);
            windowLength = p.epochLength;
            spent = 0;
            emit WindowOpened(uint64(block.timestamp), p.epochLength);
        }
        uint256 budget = p.epochRecBudget;
        uint256 mine = spentByProducer[start][msg.sender];
        // Las restas saturan: si la gobernanza bajó el presupuesto o el tope a mitad de ventana, no queda nada.
        (, uint256 room) = Math.trySub(budget, spent);
        (, uint256 myRoom) = Math.trySub(budget * p.producerCapBps / BPS, mine);
        uint256 rate = p.recPerPointE18;
        if (rate != 0) points = Math.min(pending, Math.min(room, myRoom) / rate);
        if (points == 0) revert BudgetExhausted();
        rec = points * rate;

        // Seguro: `spent + rec <= epochRecBudget`, que es uint128.
        // forge-lint: disable-next-line(unsafe-typecast)
        windowSpent = uint128(spent + rec);
        spentByProducer[start][msg.sender] = mine + rec;
        pointsUnclaimed[passportId] = pending - points;
        try token.mint(to, REC_ID, rec) {
            emit RecClaimed(passportId, msg.sender, to, points, rec, pending - points);
        } catch {
            revert RecMintFailed();
        }
    }

    /// @notice Apelación (N2): reinicia los cupos de impugnación de un pasaporte cuya atestación quedó `Revoked`.
    /// @dev Sólo `DEFAULT_ADMIN_ROLE` (Timelock/comité en producción). No rehabilita a atestadores impugnados
    ///      (ver `pardon`).
    function resetChallenges(uint256 passportId) external onlyRole(DEFAULT_ADMIN_ROLE) {
        Attestation storage a = _attestations[passportId];
        if (a.status != Status.Revoked) revert NotRevoked(passportId);
        a.challenges = 0;
        emit ChallengesReset(passportId, msg.sender);
    }

    /// @notice Apelación (N2): permite que un atestador impugnado vuelva a atestar ese pasaporte.
    function pardon(uint256 passportId, address attester) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (!challengedAttester[passportId][attester]) revert NotChallenged();
        challengedAttester[passportId][attester] = false;
        emit Pardoned(passportId, attester, msg.sender);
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
