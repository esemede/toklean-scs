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
///         cualquiera la finaliza: los puntos se suman al productor y se emite REC dentro del presupuesto de la época.
/// @dev Reglas:
///      - Los puntos de impacto son intransferibles: no existe ninguna función para moverlos ni restarlos.
///      - Los puntos y la ventana de impugnación usan la versión de reglas vigente al atestar (queda guardada).
///        La emisión de REC (tasa, duración de época y presupuesto) usa la versión vigente al finalizar: es política
///        monetaria del momento, y así la gobernanza puede recortarla de inmediato publicando una versión nueva.
///      - El productor es el fabricante del pasaporte (`manufacturer`), que no cambia aunque el NFT se venda.
///      - Si la emisión de REC falla (sin `MINTER_ROLE`, token en pausa, receptor que rechaza ERC-1155) los puntos
///        igual se acreditan y el REC no emitido se pierde (no queda deuda).
///      Anti-trampa incluido: atestador ≠ fabricante; una atestación por pasaporte; tope de puntos por masa;
///      ventana de impugnación; presupuesto de REC por época.
///      Pendiente para fases siguientes (COMUNIDAD.md §3.5): peso por compradores distintos y antigüedad de cuentas,
///      exclusión de cuentas vinculadas, bond del comercio que se reduce por disputas perdidas o fraude, premio al
///      impugnador que acierta, impugnación abierta a cualquiera (hoy sólo `CHALLENGER_ROLE`), decaimiento por
///      temporada y gate de "comercio validado por el comité" (hoy basta la certificación del auditor).
contract ImpactLedger is AccessControl, ReentrancyGuard {
    bytes32 public constant ATTESTER_ROLE = keccak256("ATTESTER_ROLE");
    bytes32 public constant CHALLENGER_ROLE = keccak256("CHALLENGER_ROLE");
    uint8 internal constant CERTIFIED = 1;

    enum Status {
        None,
        Pending,
        Revoked,
        Final
    }

    struct Attestation {
        address producer;
        uint64 attestedAt;
        uint32 ruleVersion;
        address attester;
        Status status;
        uint256 points;
    }

    ToKleanToken public immutable token;
    IImpactPassport public immutable passports;
    RuleBook public immutable rules;
    uint256 internal immutable REC_ID;

    mapping(uint256 passportId => Attestation) private _attestations;
    /// @notice Puntos de impacto finalizados por cuenta (sólo suben, con `finalize`).
    mapping(address account => uint256) public pointsOf;
    /// @notice Puntos finalizados por época y cuenta (época = `block.timestamp / epochLength` vigente al finalizar).
    mapping(uint256 epoch => mapping(address account => uint256)) public pointsInEpoch;
    /// @notice REC efectivamente emitidos por época (nunca supera el `epochRecBudget` vigente al emitir).
    mapping(uint256 epoch => uint256) public recMintedInEpoch;

    event Attested(
        uint256 indexed passportId,
        address indexed producer,
        address indexed attester,
        uint256 points,
        uint256 ruleVersion,
        bytes32 evidenceHash,
        string uri
    );
    event Challenged(
        uint256 indexed passportId, address indexed challenger, bytes32 evidenceHash, string uri
    );
    event Finalized(uint256 indexed passportId, address indexed producer, uint256 points, uint256 recMinted);

    error NotCertified(uint256 passportId);
    error SelfAttestation();
    error AlreadyAttested(uint256 passportId);
    error ZeroPoints();
    error PointsAboveCap(uint256 points, uint256 cap);
    error NotPending(uint256 passportId);
    error ChallengeWindowClosed(uint256 passportId);
    error ChallengeWindowOpen(uint256 passportId);
    error InsufficientGas();

    constructor(ToKleanToken token_, IImpactPassport passports_, RuleBook rules_, address admin) {
        token = token_;
        passports = passports_;
        rules = rules_;
        REC_ID = token_.REC();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }

    /// @notice Atesta los puntos de impacto de un pasaporte certificado (los calcula el auditor fuera de la cadena
    ///         con la fórmula del documento de la versión vigente; la evidencia va en `evidenceHash`/`uri`).
    function attest(uint256 passportId, uint256 points, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(ATTESTER_ROLE)
    {
        IImpactPassport.Product memory p = passports.getProduct(passportId);
        if (p.status != CERTIFIED) revert NotCertified(passportId);
        if (p.manufacturer == msg.sender) revert SelfAttestation();
        Attestation storage a = _attestations[passportId];
        if (a.status != Status.None) revert AlreadyAttested(passportId);
        if (points == 0) revert ZeroPoints();

        uint256 version = rules.activeVersion();
        uint256 cap = uint256(rules.paramsOf(version).maxPointsPerKg) * p.massGrams / 1000;
        if (points > cap) revert PointsAboveCap(points, cap);

        a.producer = p.manufacturer;
        a.attestedAt = uint64(block.timestamp);
        // Seguro: cada versión exige una transacción de gobernanza; 2^32 versiones es inalcanzable.
        // forge-lint: disable-next-line(unsafe-typecast)
        a.ruleVersion = uint32(version);
        a.attester = msg.sender;
        a.status = Status.Pending;
        a.points = points;
        emit Attested(passportId, p.manufacturer, msg.sender, points, version, evidenceHash, uri);
    }

    /// @notice Revoca una atestación pendiente dentro de su ventana de impugnación (incluye el último segundo).
    function challenge(uint256 passportId, bytes32 evidenceHash, string calldata uri)
        external
        onlyRole(CHALLENGER_ROLE)
    {
        Attestation storage a = _pending(passportId);
        if (block.timestamp > _windowEnd(a)) revert ChallengeWindowClosed(passportId);
        a.status = Status.Revoked;
        emit Challenged(passportId, msg.sender, evidenceHash, uri);
    }

    /// @notice Finaliza una atestación pendiente cuya ventana ya cerró. Cualquiera puede llamarla.
    /// @dev Exige que el pasaporte siga certificado: si el auditor lo revocó, la atestación queda pendiente y sin
    ///      efecto. El presupuesto de la época se reserva antes de llamar al token (y se libera si falla), así una
    ///      reentrada desde el receptor del ERC-1155 no puede superar el presupuesto.
    function finalize(uint256 passportId) external nonReentrant returns (uint256 recMinted) {
        Attestation storage a = _pending(passportId);
        if (block.timestamp <= _windowEnd(a)) revert ChallengeWindowOpen(passportId);
        if (passports.statusOf(passportId) != CERTIFIED) revert NotCertified(passportId);

        address producer = a.producer;
        uint256 points = a.points;
        a.status = Status.Final;

        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        uint256 epoch = block.timestamp / p.epochLength;
        pointsOf[producer] += points;
        pointsInEpoch[epoch][producer] += points;

        uint256 used = recMintedInEpoch[epoch];
        // `recPerPointE18` ya está en unidades mínimas de REC (18 decimales) por punto entero.
        uint256 amount = Math.saturatingMul(points, p.recPerPointE18);
        if (used >= p.epochRecBudget) amount = 0;
        else amount = Math.min(amount, p.epochRecBudget - used);

        if (amount > 0) {
            recMintedInEpoch[epoch] = used + amount;
            uint256 gasBefore = gasleft();
            try token.mint(producer, REC_ID, amount) {
                recMinted = amount;
            } catch {
                // Si el token se quedó sin gas por culpa de quien llama (regla 63/64), se revierte todo: si no,
                // cualquiera podría finalizar con gas justo y negarle el REC al productor.
                if (gasleft() <= gasBefore / 63) revert InsufficientGas();
                recMintedInEpoch[epoch] = used;
            }
        }
        emit Finalized(passportId, producer, points, recMinted);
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
