// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {MarketplaceBase} from "./MarketplaceBase.t.sol";
import {CircularProductNFT} from "../src/CircularProductNFT.sol";
import {ToKleanToken} from "../src/token/ToKleanToken.sol";
import {RuleBook} from "../src/community/RuleBook.sol";
import {ImpactLedger, IImpactPassport} from "../src/community/ImpactLedger.sol";

/// @dev Pasaporte simulado: todos certificados salvo que se cambie su estado; 10 kg de masa, 8 kg reciclados.
contract MockPassport is IImpactPassport {
    address public prod;
    mapping(uint256 => uint8) public statusOverride; // 0 = certificado; si no, estado + 1

    constructor(address p) {
        prod = p;
    }

    function setStatus(uint256 id, uint8 status) external {
        statusOverride[id] = status + 1;
    }

    function statusOf(uint256 id) public view returns (uint8) {
        uint8 s = statusOverride[id];
        return s == 0 ? 1 : s - 1;
    }

    function manufacturerOf(uint256) external view returns (address) {
        return prod;
    }

    function getProduct(uint256 id) external view returns (Product memory r) {
        r.manufacturer = prod;
        r.massGrams = 10_000;
        r.recycledGrams = 8_000;
        r.status = statusOf(id);
    }
}

/// @dev Productor-contrato con callback ERC-1155 costoso (auditoría H5).
contract HeavyReceiver {
    uint256[200] slots;

    function claim(ImpactLedger l, uint256 id) external returns (uint256 rec) {
        (, rec) = l.claimRec(id, address(this));
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4) {
        for (uint256 i; i < 6; ++i) {
            slots[i] = block.number + i;
        }
        return this.onERC1155Received.selector;
    }

    function supportsInterface(bytes4) external pure returns (bool) {
        return true;
    }
}

/// @dev Productor-contrato que intenta reentrar en `claimRec` desde el callback del ERC-1155.
contract ReentrantProducer {
    ImpactLedger public ledger;
    uint256 public otherId;
    bool public reentered;

    function arm(ImpactLedger l, uint256 other) external {
        ledger = l;
        otherId = other;
    }

    function claim(uint256 id) external returns (uint256 rec) {
        (, rec) = ledger.claimRec(id, address(this));
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4) {
        try ledger.claimRec(otherId, address(this)) {
            reentered = true;
        } catch {}
        return this.onERC1155Received.selector;
    }

    function supportsInterface(bytes4) external pure returns (bool) {
        return true;
    }
}

/// @notice Regresiones de la auditoría de `ciberseguridad` sobre `ImpactLedger`/`RuleBook` (commit b401834):
///         cada prueba reproduce el ataque original y verifica el comportamiento corregido.
contract ImpactLedgerSecurityTest is MarketplaceBase {
    RuleBook rules;
    ImpactLedger ledger;
    address challenger = makeAddr("challenger");
    address attester2 = makeAddr("attester2");
    address attester3 = makeAddr("attester3");
    address attester4 = makeAddr("attester4");
    bytes32 constant DOC = keccak256("reglas");

    function setUp() public override {
        super.setUp();
        rules = new RuleBook(admin, DOC, "v1");
        ledger = new ImpactLedger(token, IImpactPassport(address(products)), rules, admin);
        vm.startPrank(admin);
        ledger.grantRole(ledger.ATTESTER_ROLE(), verifier);
        ledger.grantRole(ledger.ATTESTER_ROLE(), attester2);
        ledger.grantRole(ledger.ATTESTER_ROLE(), attester3);
        ledger.grantRole(ledger.ATTESTER_ROLE(), attester4);
        ledger.grantRole(ledger.CHALLENGER_ROLE(), challenger);
        token.grantRole(token.MINTER_ROLE(), address(ledger));
        vm.stopPrank();
    }

    function _pub(RuleBook r, uint128 rate, uint128 budget, uint64 epochLen) internal {
        RuleBook.Params memory p = r.paramsOf(r.activeVersion());
        p.recPerPointE18 = rate;
        p.epochRecBudget = budget;
        p.epochLength = epochLen;
        p.producerCapBps = 10_000; // un solo productor en estas pruebas; el tope por productor (N6) va aparte
        vm.prank(admin);
        r.publish(DOC, "v", p);
    }

    function _attestAs(address who, uint256 id, uint256 pts) internal {
        vm.prank(who);
        ledger.attest(id, pts, bytes32(uint256(1)), "u");
    }

    function _attested(uint256 pts) internal returns (uint256 id) {
        id = _certifiedProduct(seller);
        _attestAs(verifier, id, pts);
    }

    function _challenge(uint256 id) internal {
        vm.prank(challenger);
        ledger.challenge(id, bytes32(uint256(2)), "x");
    }

    function _claim(uint256 id) internal returns (uint256 rec) {
        vm.prank(manufacturer);
        (, rec) = ledger.claimRec(id, manufacturer);
    }

    // H1: finalizar con la emisión apagada ya no hace perder el REC: queda reclamable y se cobra al encenderla.
    function test_H1_FinalizeWhileBudgetZeroKeepsRecClaimable() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + 3 days + 1);
        vm.prank(stranger);
        ledger.finalize(id);
        assertEq(ledger.pointsUnclaimed(id), 5_000);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(id);

        _pub(rules, 1e15, 10 ether, 7 days); // la gobernanza activa la emisión después
        assertEq(_claim(id), 5 ether);
        assertEq(token.balanceOf(manufacturer, REC), 5 ether);
        assertEq(ledger.pointsUnclaimed(id), 0);
    }

    // H2: cambiar `epochLength` no reabre la ventana en curso: nunca más que el presupuesto por ventana.
    function test_H2_EpochLengthChangeDoesNotReopenTheWindow() public {
        _pub(rules, 1e15, 10 ether, 7 days);
        uint256 a = _attested(16_000);
        uint256 b = _attested(16_000);
        vm.warp(block.timestamp + 3 days + 1);
        ledger.finalize(a);
        ledger.finalize(b);
        uint256 opened = vm.getBlockTimestamp();
        assertEq(_claim(a), 10 ether);

        _pub(rules, 1e15, 10 ether, 6 days); // cambio "inocente" de duración
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(b);
        _pub(rules, 1e15, 10 ether, 1 days); // ni siquiera con la mínima
        vm.warp(opened + 1 days);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(b);
        vm.warp(opened + 7 days - 1);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(b);
        assertEq(token.balanceOf(manufacturer, REC), 10 ether, "10 REC en la ventana con presupuesto 10");

        // Cerrada la ventana original (7 días), se abre otra con la duración vigente (1 día).
        vm.warp(opened + 7 days);
        assertEq(_claim(b), 10 ether);
        assertEq(ledger.windowStart(), opened + 7 days);
        assertEq(ledger.windowLength(), 1 days);
    }

    // H3: el atestador y el productor no pueden impugnar (ni siquiera si el atestador perdió su rol, N1).
    function test_H3_ConflictedChallengersAreRejected() public {
        uint256 id = _attested(1_000);
        bytes32 role = ledger.CHALLENGER_ROLE();
        bytes32 attesterRole = ledger.ATTESTER_ROLE();
        vm.startPrank(admin);
        ledger.grantRole(role, verifier);
        ledger.grantRole(role, manufacturer);
        vm.stopPrank();

        vm.expectRevert(ImpactLedger.ChallengerIsAttester.selector);
        vm.prank(verifier);
        ledger.challenge(id, bytes32(uint256(2)), "x");
        vm.prank(admin);
        ledger.revokeRole(attesterRole, verifier);
        vm.expectRevert(ImpactLedger.ConflictedChallenger.selector);
        vm.prank(verifier);
        ledger.challenge(id, bytes32(uint256(2)), "x");
        vm.expectRevert(ImpactLedger.ConflictedChallenger.selector);
        vm.prank(manufacturer);
        ledger.challenge(id, bytes32(uint256(2)), "x");
        assertEq(uint8(ledger.attestationOf(id).status), uint8(ImpactLedger.Status.Pending));
    }

    // H3: tras una impugnación el pasaporte se puede volver a atestar por otro atestador, no por el impugnado
    //     ni por el fabricante, hasta `MAX_CHALLENGES` impugnaciones.
    function test_H3_ReattestAfterChallengeWithLimit() public {
        uint256 id = _attested(1_000);
        _challenge(id);
        assertTrue(ledger.challengedAttester(id, verifier));

        vm.expectRevert(ImpactLedger.ChallengedAttester.selector);
        _attestAs(verifier, id, 10_000);
        bytes32 role = ledger.ATTESTER_ROLE();
        vm.prank(admin);
        ledger.grantRole(role, manufacturer);
        vm.expectRevert(ImpactLedger.SelfAttestation.selector);
        _attestAs(manufacturer, id, 10_000);

        _attestAs(attester2, id, 10_000);
        ImpactLedger.Attestation memory a = ledger.attestationOf(id);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Pending));
        assertEq(a.attester, attester2);
        assertEq(a.attempt, 2);
        assertEq(a.challenges, 1);
        assertEq(a.points, 10_000);
        assertEq(a.attestedAt, block.timestamp);

        _challenge(id);
        _attestAs(attester3, id, 10_000);
        _challenge(id);
        assertEq(ledger.attestationOf(id).challenges, 3);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.TooManyChallenges.selector, id));
        _attestAs(attester4, id, 10_000);
    }

    // H3: una atestación re-emitida tiene su propia ventana y se finaliza normalmente; `Final` no se re-atesta.
    function test_H3_ReattestedPassportFinalizesOnce() public {
        uint256 id = _attested(1_000);
        _challenge(id);
        vm.warp(block.timestamp + 1 days);
        _attestAs(attester2, id, 2_000);
        vm.warp(block.timestamp + 3 days);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.ChallengeWindowOpen.selector, id));
        ledger.finalize(id);
        vm.warp(block.timestamp + 1);
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 2_000);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AlreadyAttested.selector, id));
        _attestAs(attester3, id, 2_000);
    }

    // H4: el tope usa la masa RECICLADA: inflar la masa declarada ya no sube el tope.
    function test_H4_MassInflationDoesNotRaiseCap() public {
        uint256 batchId = _batchAtManufacturer(10_000);
        CircularProductNFT.MaterialInput[] memory inputs = new CircularProductNFT.MaterialInput[](1);
        inputs[0] = CircularProductNFT.MaterialInput({batchId: batchId, grams: 8_000});
        vm.prank(manufacturer);
        uint256 id = products.manufacture(seller, "inflada", 26_666, inputs, _energy(8000), _input(), 0);
        vm.prank(verifier);
        products.certify(id, true, EV, URI);

        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.PointsAboveCap.selector, 53_332, 16_000));
        _attestAs(verifier, id, 53_332);
        _attestAs(verifier, id, 16_000); // 2.000 por kg x 8 kg reciclados
        assertEq(ledger.attestationOf(id).points, 16_000);
    }

    // H5: con el modelo pull, quien finaliza no llama al token: ningún presupuesto de gas deja al productor sin REC.
    function test_H5_TightGasFinalizeCannotGriefHeavyReceiver() public {
        HeavyReceiver prod = new HeavyReceiver();
        MockPassport mp = new MockPassport(address(prod));
        RuleBook r = new RuleBook(admin, DOC, "v1");
        _pub(r, 1e15, 10 ether, 7 days);
        ImpactLedger l = new ImpactLedger(token, IImpactPassport(address(mp)), r, admin);
        vm.startPrank(admin);
        l.grantRole(l.ATTESTER_ROLE(), verifier);
        token.grantRole(token.MINTER_ROLE(), address(l));
        vm.stopPrank();
        vm.prank(verifier);
        l.attest(1, 5_000, bytes32(uint256(1)), "u");
        vm.warp(block.timestamp + 3 days + 1);

        bool sawSuccess;
        for (uint256 g = 20_000; g < 400_000; g += 1_000) {
            uint256 snap = vm.snapshotState();
            vm.prank(stranger);
            (bool ok,) = address(l).call{gas: g}(abi.encodeCall(ImpactLedger.finalize, (1)));
            if (ok) {
                sawSuccess = true;
                assertEq(l.pointsUnclaimed(1), 5_000, "finalizar con poco gas no reduce lo pendiente");
            } else {
                assertEq(uint8(l.attestationOf(1).status), uint8(ImpactLedger.Status.Pending));
            }
            vm.revertToState(snap);
        }
        assertTrue(sawSuccess, "nunca finalizo");

        vm.prank(stranger);
        l.finalize(1);
        vm.expectRevert(ImpactLedger.NotProducer.selector);
        vm.prank(stranger);
        l.claimRec(1, stranger);
        assertEq(prod.claim(l, 1), 5 ether);
        assertEq(token.balanceOf(address(prod), REC), 5 ether);
    }

    // H5: reentrar en `claimRec` desde el callback del ERC-1155 no emite más que el presupuesto.
    function test_H5_ReentrantClaimIsBlocked() public {
        ReentrantProducer prod = new ReentrantProducer();
        MockPassport mp = new MockPassport(address(prod));
        RuleBook r = new RuleBook(admin, DOC, "v1");
        _pub(r, 1e15, 6 ether, 7 days);
        ImpactLedger l = new ImpactLedger(token, IImpactPassport(address(mp)), r, admin);
        vm.startPrank(admin);
        l.grantRole(l.ATTESTER_ROLE(), verifier);
        token.grantRole(token.MINTER_ROLE(), address(l));
        vm.stopPrank();
        vm.startPrank(verifier);
        l.attest(1, 5_000, bytes32(uint256(1)), "u");
        l.attest(2, 5_000, bytes32(uint256(1)), "u");
        vm.stopPrank();
        vm.warp(block.timestamp + 3 days + 1);
        l.finalize(1);
        l.finalize(2);
        prod.arm(l, 2);

        assertEq(prod.claim(1), 5 ether);
        assertFalse(prod.reentered(), "la reentrada debe fallar");
        assertEq(l.windowSpent(), 5 ether);
        assertEq(l.pointsUnclaimed(2), 5_000);
        assertEq(prod.claim(2), 1 ether, "solo lo que queda del presupuesto");
        assertEq(l.windowSpent(), 6 ether);
        assertEq(token.balanceOf(address(prod), REC), 6 ether);
    }

    // H6: si el pasaporte se revoca tras la ventana, la atestación ya no queda en el limbo: cualquiera la anula.
    function test_H6_VoidAfterPassportRevoked() public {
        uint256 id = _attested(5_000);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.StillCertified.selector, id));
        ledger.voidAttestation(id);

        vm.warp(block.timestamp + 3 days + 1);
        address v2 = makeAddr("v2");
        vm.startPrank(admin);
        products.grantRole(products.VERIFIER_ROLE(), v2);
        vm.stopPrank();
        vm.prank(v2);
        products.certify(id, false, EV, URI);

        vm.expectEmit(address(ledger));
        emit ImpactLedger.Voided(id, stranger, verifier, 1);
        vm.prank(stranger);
        ledger.voidAttestation(id);
        ImpactLedger.Attestation memory a = ledger.attestationOf(id);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Revoked));
        assertEq(a.challenges, 0, "anular no cuenta como impugnacion");
        assertFalse(ledger.challengedAttester(id, verifier));

        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        ledger.finalize(id);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        ledger.voidAttestation(id);
        // En `CircularProductNFT` el pasaporte revocado es terminal: no se puede volver a atestar.
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotCertified.selector, id));
        _attestAs(attester2, id, 5_000);
    }

    // H6: con un pasaporte que vuelve a certificarse, la anulación permite re-atestar, incluso al mismo atestador.
    function test_H6_VoidAllowsReattestIfRecertified() public {
        MockPassport mp = new MockPassport(manufacturer);
        ImpactLedger l = new ImpactLedger(token, IImpactPassport(address(mp)), rules, admin);
        bytes32 role = l.ATTESTER_ROLE();
        vm.prank(admin);
        l.grantRole(role, verifier);
        vm.prank(verifier);
        l.attest(7, 1_000, bytes32(uint256(1)), "u");
        mp.setStatus(7, 3); // Revoked
        l.voidAttestation(7);
        mp.setStatus(7, 1); // Certified de nuevo
        vm.prank(verifier);
        l.attest(7, 1_000, bytes32(uint256(1)), "u");
        assertEq(l.attestationOf(7).attempt, 2);
        assertEq(l.attestationOf(7).challenges, 0);
    }

    // H10: direcciones cero en los constructores.
    function test_H10_ConstructorRejectsZeroAddresses() public {
        IImpactPassport pp = IImpactPassport(address(products));
        vm.expectRevert(ImpactLedger.ZeroAddress.selector);
        new ImpactLedger(ToKleanToken(address(0)), pp, rules, admin);
        vm.expectRevert(ImpactLedger.ZeroAddress.selector);
        new ImpactLedger(token, IImpactPassport(address(0)), rules, admin);
        vm.expectRevert(ImpactLedger.ZeroAddress.selector);
        new ImpactLedger(token, pp, RuleBook(address(0)), admin);
        vm.expectRevert(ImpactLedger.ZeroAddress.selector);
        new ImpactLedger(token, pp, rules, address(0));
        vm.expectRevert(RuleBook.ZeroAddress.selector);
        new RuleBook(address(0), DOC, "v1");
    }
}

/// @dev Actor aleatorio para el invariante: atesta, impugna, anula, quita y devuelve el rol de atestador, finaliza,
///      reclama, cambia la duración de la época y avanza el tiempo. Registra en "fantasmas" lo que debería haber
///      pasado.
contract ImpactHandler is Test {
    ImpactLedger public l;
    RuleBook public r;
    MockPassport public mp;
    ToKleanToken public tk;
    address public admin;
    address public producer;
    address public challenger;
    address[3] public attesters;

    uint256 public constant IDS = 12;
    uint256 public ghostPoints;
    uint256 public ghostMinted;
    uint256 public ghostConverted;
    bool public pointsMovedOutsideFinalize;
    bool public windowOverspent;
    bool public producerOverspent;

    constructor(
        ImpactLedger l_,
        RuleBook r_,
        MockPassport mp_,
        ToKleanToken tk_,
        address admin_,
        address challenger_,
        address[3] memory attesters_
    ) {
        l = l_;
        r = r_;
        mp = mp_;
        tk = tk_;
        admin = admin_;
        producer = mp_.prod();
        challenger = challenger_;
        attesters = attesters_;
    }

    modifier pointsUnchanged() {
        uint256 before = l.pointsOf(producer);
        _;
        if (l.pointsOf(producer) != before) pointsMovedOutsideFinalize = true;
    }

    function attest(uint256 seed, uint256 who, uint256 pts) external pointsUnchanged {
        vm.prank(attesters[who % 3]);
        try l.attest(seed % IDS + 1, bound(pts, 1, 16_000), bytes32(uint256(1)), "u") {} catch {}
    }

    function challenge(uint256 seed) external pointsUnchanged {
        vm.prank(challenger);
        try l.challenge(seed % IDS + 1, bytes32(uint256(2)), "x") {} catch {}
    }

    function revokeAndVoid(uint256 seed) external pointsUnchanged {
        uint256 id = seed % IDS + 1;
        mp.setStatus(id, 3);
        try l.voidAttestation(id) {} catch {}
    }

    function toggleAttester(uint256 who) external pointsUnchanged {
        address a = attesters[who % 3];
        bytes32 role = l.ATTESTER_ROLE();
        vm.startPrank(admin);
        if (l.hasRole(role, a)) l.revokeRole(role, a);
        else l.grantRole(role, a);
        vm.stopPrank();
    }

    function voidAny(uint256 seed) external pointsUnchanged {
        try l.voidAttestation(seed % IDS + 1) {} catch {}
    }

    function finalize(uint256 seed) external {
        uint256 id = seed % IDS + 1;
        uint256 before = l.pointsOf(producer);
        try l.finalize(id) {
            ghostPoints += l.attestationOf(id).points;
        } catch {}
        if (l.pointsOf(producer) < before) pointsMovedOutsideFinalize = true;
    }

    function claim(uint256 seed) external pointsUnchanged {
        RuleBook.Params memory p = r.paramsOf(r.activeVersion());
        vm.prank(producer);
        try l.claimRec(seed % IDS + 1, producer) returns (uint256 conv, uint256 got) {
            ghostConverted += conv;
            ghostMinted += got;
        } catch {}
        if (l.windowSpent() > p.epochRecBudget) windowOverspent = true;
        if (
            l.spentByProducer(l.windowStart(), producer)
                > uint256(p.epochRecBudget) * p.producerCapBps / 10_000
        ) {
            producerOverspent = true;
        }
    }

    function totalUnclaimed() external view returns (uint256 sum) {
        for (uint256 i = 1; i <= IDS; ++i) {
            sum += l.pointsUnclaimed(i);
        }
    }

    function setEpochLength(uint256 len) external pointsUnchanged {
        RuleBook.Params memory p = r.paramsOf(r.activeVersion());
        p.epochLength = uint64(bound(len, r.MIN_EPOCH_LENGTH(), r.MAX_EPOCH_LENGTH()));
        vm.prank(admin);
        r.publish(keccak256("reglas"), "", p);
    }

    function warp(uint256 dt) external pointsUnchanged {
        vm.warp(block.timestamp + bound(dt, 0, 10 days));
    }
}

/// @notice Invariantes del libro de impacto: el REC emitido en una ventana nunca supera el presupuesto ni el tope por
///         productor, los puntos sólo suben con `finalize`, puntos pendientes + convertidos = puntos acreditados, y
///         todo lo emitido corresponde a reclamos del productor.
contract ImpactLedgerInvariantTest is StdInvariant, Test {
    uint128 constant BUDGET = 10 ether;
    ImpactHandler handler;
    ImpactLedger ledger;
    ToKleanToken token;
    address producer = makeAddr("producer");

    function setUp() public {
        vm.warp(1_750_000_000);
        address admin = makeAddr("admin");
        address[3] memory attesters = [makeAddr("a1"), makeAddr("a2"), makeAddr("a3")];
        token = new ToKleanToken(admin, 1_000_000 ether);
        MockPassport mp = new MockPassport(producer);
        RuleBook rules = new RuleBook(admin, keccak256("reglas"), "v1");
        RuleBook.Params memory p = rules.paramsOf(1);
        p.epochRecBudget = BUDGET;
        vm.prank(admin);
        rules.publish(keccak256("reglas"), "", p);
        ledger = new ImpactLedger(token, IImpactPassport(address(mp)), rules, admin);
        handler = new ImpactHandler(ledger, rules, mp, token, admin, makeAddr("challenger"), attesters);

        vm.startPrank(admin);
        for (uint256 i; i < 3; ++i) {
            ledger.grantRole(ledger.ATTESTER_ROLE(), attesters[i]);
        }
        ledger.grantRole(ledger.CHALLENGER_ROLE(), makeAddr("challenger"));
        token.grantRole(token.MINTER_ROLE(), address(ledger));
        rules.grantRole(rules.GOVERNOR_ROLE(), admin);
        vm.stopPrank();
        targetContract(address(handler));
    }

    function invariant_WindowSpentNeverExceedsBudget() public view {
        assertLe(ledger.windowSpent(), BUDGET);
        assertFalse(handler.windowOverspent());
    }

    function invariant_ProducerNeverExceedsItsShare() public view {
        // `producerCapBps` de la versión 1 (25 %); el handler sólo cambia la duración de la época.
        assertLe(ledger.spentByProducer(ledger.windowStart(), producer), uint256(BUDGET) * 2_500 / 10_000);
        assertFalse(handler.producerOverspent());
    }

    function invariant_UnclaimedPlusConvertedEqualsCredited() public view {
        assertEq(handler.totalUnclaimed() + handler.ghostConverted(), ledger.pointsOf(producer));
    }

    function invariant_PointsOnlyRiseWithFinalize() public view {
        assertFalse(handler.pointsMovedOutsideFinalize());
        assertEq(ledger.pointsOf(producer), handler.ghostPoints());
    }

    function invariant_MintedRecMatchesClaims() public view {
        assertEq(token.balanceOf(producer, token.REC()), handler.ghostMinted());
    }
}
