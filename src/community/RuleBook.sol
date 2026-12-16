// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

/// @title RuleBook
/// @notice Versiones numeradas e inmutables de las reglas operativas del protocolo ToKlean (docs/COMUNIDAD.md §2.3).
///         Cada versión guarda el hash del documento de reglas (en IPFS) y los parámetros numéricos que necesitan
///         otros contratos (pesos de impacto, emisión de REC, ventanas). La versión vigente es siempre la última
///         publicada; las anteriores nunca se editan, así cada puntaje puede citar con qué reglas se calculó.
/// @dev - La versión 1 ("base Ley REP") se publica en el constructor con parámetros de EJEMPLO (ver `_exampleParams`).
///      - `GOVERNOR_ROLE` publica versiones nuevas. En producción debe tenerlo el Timelock de la gobernanza; en
///        testnet, el admin. `DEFAULT_ADMIN_ROLE` sólo administra roles.
///      - La URI del documento sólo se emite en `RulesPublished`: el contrato guarda su hash (`docHash`), y el
///        indexador comprueba que el documento descargado coincide con él.
///      - Las reglas son las del protocolo: no obligan legalmente a nadie ni sustituyen la Ley REP 20.920.
contract RuleBook is AccessControl {
    bytes32 public constant GOVERNOR_ROLE = keccak256("GOVERNOR_ROLE");

    /// @notice Cantidad de tipos de material: debe coincidir con `MaterialType` de `src/common/Types.sol` (16).
    uint256 public constant MATERIAL_TYPES = 16;
    uint256 internal constant BPS = 10_000;

    /// @notice Límites duros de los parámetros de emisión y de plazos (H9 de la auditoría). Acotan el daño de un error
    ///         o de una gobernanza capturada; los valores reales los propone `contador` dentro de estos márgenes.
    /// @dev - Época ≥ 1 día: una época corta multiplica la emisión por unidad de tiempo.
    ///      - Época ≤ 90 días: la ventana de emisión de `ImpactLedger` no se reabre al cambiar la duración, así que
    ///        una época enorme publicada por error congelaría la emisión; 90 días acota ese daño.
    ///      - Impugnación entre 1 y 30 días: menos de 1 día no deja reaccionar a un impugnador; más de 30 retrasa sin
    ///        motivo los puntos legítimos.
    ///      - Presupuesto ≤ 1.000.000 REC por época y tasa ≤ 1 REC por punto on-chain (1.000 veces la tasa de ejemplo
    ///        de la versión 1): techos absolutos, no recomendaciones.
    uint64 public constant MIN_EPOCH_LENGTH = 1 days;
    uint64 public constant MAX_EPOCH_LENGTH = 90 days;
    uint64 public constant MIN_CHALLENGE_WINDOW = 1 days;
    uint64 public constant MAX_CHALLENGE_WINDOW = 30 days;
    uint128 public constant MAX_EPOCH_REC_BUDGET = 1_000_000 ether;
    uint128 public constant MAX_REC_PER_POINT = 1 ether;
    /// @notice Tope duro de `maxPointsPerKg` (N8 de la re-auditoría): 100.000 puntos on-chain por kg reciclado, 50
    ///         veces el tope de la versión 1 (2.000). Criterio: deja margen para cambiar de escala o premiar materiales
    ///         difíciles sin permitir que una versión multiplique los puntos sin límite (los puntos servirán para
    ///         reputación y, a futuro, voto). Con `recycledGrams` en uint96 acota los puntos de un pasaporte a < 2^103,
    ///         y `puntos × MAX_REC_PER_POINT` no desborda uint256.
    uint64 public constant MAX_POINTS_PER_KG = 100_000;

    /// @notice Parámetros numéricos de una versión de reglas.
    /// @dev Unidades:
    ///      - `materialWeightBps[i]`: peso del material `MaterialType(i)` respecto del material de referencia
    ///        (10.000 = 1,0). Tope 10.000.
    ///      - `reuseBonusBps`, `energyRenewableBonusBps`, `circularityBonusBps`: bonos en bps (tope 10.000 = +100 %).
    ///      - `energyEmissionPenaltyBpsPerKg`: castigo en bps por cada kg de CO2e de energía por kg de producto.
    ///      - `maxPointsPerKg`: tope de puntos por kg de material RECICLADO del producto (lo aplica
    ///        `ImpactLedger` con `recycledGrams`, que sale de lotes consumidos on-chain). Rango
    ///        [1, `MAX_POINTS_PER_KG`].
    ///        Los puntos son enteros; la escala la define el documento de la versión (la 1 usa milipuntos:
    ///        1 punto del documento = 1.000 puntos on-chain).
    ///      - `recPerPointE18`: REC emitidos por punto entero, en unidades mínimas (18 decimales): el monto es
    ///        `puntos × recPerPointE18` wei de REC (1e15 = 0,001 REC por punto). Puede ser 0 (sin emisión).
    ///        Tope `MAX_REC_PER_POINT`. `ImpactLedger` aplica la tasa vigente AL RECLAMAR (no al finalizar).
    ///      - `epochLength`: duración de la época de emisión, en segundos [`MIN_EPOCH_LENGTH`, `MAX_EPOCH_LENGTH`].
    ///      - `epochRecBudget`: REC máximos (wei) que `ImpactLedger` puede emitir por ventana de emisión. 0 = emisión
    ///        apagada. Tope `MAX_EPOCH_REC_BUDGET`.
    ///      - `challengeWindow`: segundos durante los que una atestación puede impugnarse
    ///        [`MIN_CHALLENGE_WINDOW`, `MAX_CHALLENGE_WINDOW`].
    ///      - `producerCapBps`: porción máxima del presupuesto de una ventana de emisión que puede cobrar un mismo
    ///        productor, en bps [1, 10.000] (N6: evita que quien reclama primero agote la ventana).
    struct Params {
        uint16[16] materialWeightBps;
        uint16 reuseBonusBps;
        uint16 energyRenewableBonusBps;
        uint16 energyEmissionPenaltyBpsPerKg;
        uint16 circularityBonusBps;
        uint64 maxPointsPerKg;
        uint64 epochLength;
        uint64 challengeWindow;
        uint128 recPerPointE18;
        uint128 epochRecBudget;
        uint16 producerCapBps;
    }

    struct Version {
        bytes32 docHash;
        uint64 publishedAt;
        Params params;
    }

    mapping(uint256 => Version) private _versions;
    uint256 private _count;

    event RulesPublished(uint256 indexed version, bytes32 docHash, string uri);

    error InvalidParam(uint256 index);
    error EmptyDocHash();
    error UnknownVersion(uint256 version);
    error ZeroAddress();

    /// @param admin Cuenta (multisig o Timelock en producción) con `DEFAULT_ADMIN_ROLE` y `GOVERNOR_ROLE`.
    /// @param docHash Hash del documento de la versión 1 (base Ley REP) en IPFS.
    /// @param uri URI del documento de la versión 1 (sólo se emite en el evento).
    constructor(address admin, bytes32 docHash, string memory uri) {
        if (admin == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(GOVERNOR_ROLE, admin);
        _publish(docHash, uri, _exampleParams());
    }

    /// @notice Publica la versión `versionCount() + 1`, que pasa a ser la vigente de inmediato.
    /// @dev Si la gobernanza necesita un plazo de aviso, lo pone el Timelock que tiene `GOVERNOR_ROLE`.
    function publish(bytes32 docHash, string calldata uri, Params calldata params)
        external
        onlyRole(GOVERNOR_ROLE)
        returns (uint256)
    {
        return _publish(docHash, uri, params);
    }

    /// @notice Número de la versión vigente (la última publicada; siempre ≥ 1).
    function activeVersion() external view returns (uint256) {
        return _count;
    }

    function versionCount() external view returns (uint256) {
        return _count;
    }

    function getVersion(uint256 version)
        external
        view
        returns (bytes32 docHash, uint64 publishedAt, Params memory params)
    {
        Version storage v = _version(version);
        return (v.docHash, v.publishedAt, v.params);
    }

    function paramsOf(uint256 version) external view returns (Params memory) {
        return _version(version).params;
    }

    function _publish(bytes32 docHash, string memory uri, Params memory p)
        internal
        returns (uint256 version)
    {
        if (docHash == bytes32(0)) revert EmptyDocHash();
        _validate(p);
        version = ++_count;
        Version storage v = _versions[version];
        v.docHash = docHash;
        v.publishedAt = uint64(block.timestamp);
        v.params = p;
        emit RulesPublished(version, docHash, uri);
    }

    /// @dev `InvalidParam(i)`: 0-15 peso de material i; 16 reuso; 17 energía renovable; 18 castigo por emisiones;
    ///      19 circularidad; 20 `maxPointsPerKg`; 21 `epochLength`; 22 `challengeWindow`; 23 `recPerPointE18`;
    ///      24 `epochRecBudget`; 25 `producerCapBps`.
    function _validate(Params memory p) internal pure {
        for (uint256 i; i < MATERIAL_TYPES; ++i) {
            if (p.materialWeightBps[i] > BPS) revert InvalidParam(i);
        }
        if (p.reuseBonusBps > BPS) revert InvalidParam(16);
        if (p.energyRenewableBonusBps > BPS) revert InvalidParam(17);
        if (p.energyEmissionPenaltyBpsPerKg > BPS) revert InvalidParam(18);
        if (p.circularityBonusBps > BPS) revert InvalidParam(19);
        if (p.maxPointsPerKg == 0 || p.maxPointsPerKg > MAX_POINTS_PER_KG) revert InvalidParam(20);
        if (p.epochLength < MIN_EPOCH_LENGTH || p.epochLength > MAX_EPOCH_LENGTH) revert InvalidParam(21);
        if (p.challengeWindow < MIN_CHALLENGE_WINDOW || p.challengeWindow > MAX_CHALLENGE_WINDOW) {
            revert InvalidParam(22);
        }
        if (p.recPerPointE18 > MAX_REC_PER_POINT) revert InvalidParam(23);
        if (p.epochRecBudget > MAX_EPOCH_REC_BUDGET) revert InvalidParam(24);
        if (p.producerCapBps == 0 || p.producerCapBps > BPS) revert InvalidParam(25);
    }

    function _version(uint256 version) internal view returns (Version storage) {
        if (version == 0 || version > _count) revert UnknownVersion(version);
        return _versions[version];
    }

    /// @dev Parámetros de la versión 1. ESTIMACIÓN / VALORES DE EJEMPLO, NO SON FACTORES REALES:
    ///      - Peso uniforme 1,0 para todos los materiales: a propósito NO diferencia materiales hasta tener
    ///        factores con fuentes públicas (openLCA/Brightway, EPA WARM) y revisión técnica (COMUNIDAD.md §10, #8).
    ///      - Bonos y castigo tomados del ejemplo ilustrativo "EcoMaceta" (COMUNIDAD.md §3.3): reuso +20 %,
    ///        energía 100 % renovable +10 %, circularidad +15 %; castigo de 1 % por kg CO2e/kg (sin fuente).
    ///      - 2.000 milipuntos (2 puntos) por kg de material reciclado como tope; 1 REC por punto (0,001 REC por
    ///        milipunto).
    ///      - Época de 7 días e impugnación de 3 días (operativos, no científicos; dentro de los límites duros).
    ///      - Presupuesto de REC por época = 0: la emisión queda APAGADA hasta que `contador` proponga el presupuesto
    ///        y el usuario lo apruebe (COMUNIDAD.md §10, #7); se activa publicando otra versión.
    ///      - Tope por productor de 25 % del presupuesto de cada ventana: al menos cuatro productores pueden cobrar
    ///        en una ventana aunque uno tenga saldo de sobra (operativo, sin fuente).
    function _exampleParams() internal pure returns (Params memory p) {
        for (uint256 i; i < MATERIAL_TYPES; ++i) {
            // forge-lint: disable-next-line(unsafe-typecast)
            p.materialWeightBps[i] = uint16(BPS); // constante 10.000: cabe en uint16
        }
        p.reuseBonusBps = 2_000;
        p.energyRenewableBonusBps = 1_000;
        p.energyEmissionPenaltyBpsPerKg = 100;
        p.circularityBonusBps = 1_500;
        p.maxPointsPerKg = 2_000;
        p.epochLength = 7 days;
        p.challengeWindow = 3 days;
        p.recPerPointE18 = 1e15;
        p.epochRecBudget = 0;
        p.producerCapBps = 2_500;
    }
}
