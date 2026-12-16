// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {MarketplaceBase} from "./MarketplaceBase.t.sol";
import {RuleBook} from "../src/community/RuleBook.sol";
import {ImpactLedger, IImpactPassport} from "../src/community/ImpactLedger.sol";

/// @dev Pasaporte simulado con productor por id: certificado salvo que se cambie su estado; 8 t recicladas.
contract MultiPassport is IImpactPassport {
    mapping(uint256 => address) public prodOf;
    mapping(uint256 => uint8) public statusOverride; // 0 = certificado; si no, estado + 1

    function set(uint256 id, address p) external {
        prodOf[id] = p;
    }

    function setStatus(uint256 id, uint8 s) external {
        statusOverride[id] = s + 1;
    }

    function statusOf(uint256 id) public view returns (uint8) {
        uint8 s = statusOverride[id];
        return s == 0 ? 1 : s - 1;
    }

    function manufacturerOf(uint256 id) external view returns (address) {
        return prodOf[id];
    }

    function getProduct(uint256 id) external view returns (Product memory r) {
        r.manufacturer = prodOf[id];
        r.massGrams = 10_000_000;
        r.recycledGrams = 8_000_000;
        r.status = statusOf(id);
    }
}

/// @dev Productor-contrato sin receptor ERC-1155 (p. ej. un contrato de fábrica antiguo).
contract NoReceiverProducer {
    function claim(ImpactLedger l, uint256 id, address to) external returns (uint256 rec) {
        (, rec) = l.claimRec(id, to);
    }
}

/// @notice Regresiones de la re-auditoría de `ciberseguridad` (N1-N10, sobre el commit 3e11694): cada prueba
///         reproduce el ataque de la re-auditoría y verifica el comportamiento corregido.
contract ImpactLedgerReauditTest is MarketplaceBase {
    RuleBook rules;
    ImpactLedger ledger; // sobre `CircularProductNFT` real
    ImpactLedger ml; // sobre `MultiPassport` (varios productores)
    MultiPassport mp;
    address challenger = makeAddr("challenger");
    address dual = makeAddr("dual"); // ATTESTER + CHALLENGER
    address a2 = makeAddr("a2");
    address a3 = makeAddr("a3");
    address a4 = makeAddr("a4");
    address prodA = makeAddr("prodA");
    address prodB = makeAddr("prodB");
    bytes32 constant DOC = keccak256("reglas");

    function setUp() public override {
        super.setUp();
        rules = new RuleBook(admin, DOC, "v1");
        ledger = new ImpactLedger(token, IImpactPassport(address(products)), rules, admin);
        mp = new MultiPassport();
        ml = new ImpactLedger(token, IImpactPassport(address(mp)), rules, admin);
        mp.set(1, prodA);
        mp.set(2, prodB);
        vm.startPrank(admin);
        ImpactLedger[2] memory ls = [ledger, ml];
        for (uint256 i; i < 2; ++i) {
            ls[i].grantRole(ls[i].ATTESTER_ROLE(), verifier);
            ls[i].grantRole(ls[i].ATTESTER_ROLE(), a2);
            ls[i].grantRole(ls[i].ATTESTER_ROLE(), a3);
            ls[i].grantRole(ls[i].ATTESTER_ROLE(), a4);
            ls[i].grantRole(ls[i].ATTESTER_ROLE(), dual);
            ls[i].grantRole(ls[i].CHALLENGER_ROLE(), dual);
            ls[i].grantRole(ls[i].CHALLENGER_ROLE(), challenger);
            token.grantRole(token.MINTER_ROLE(), address(ls[i]));
        }
        vm.stopPrank();
    }

    // ------------------------------------------------------------ helpers

    function _pub(uint128 rate, uint128 budget, uint16 capBps) internal {
        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        p.recPerPointE18 = rate;
        p.epochRecBudget = budget;
        p.producerCapBps = capBps;
        vm.prank(admin);
        rules.publish(DOC, "v", p);
    }

    function _att(ImpactLedger l, address who, uint256 id, uint256 pts) internal {
        vm.prank(who);
        l.attest(id, pts, bytes32(uint256(1)), "u");
    }

    function _chal(ImpactLedger l, address who, uint256 id) internal {
        vm.prank(who);
        l.challenge(id, bytes32(uint256(2)), "x");
    }

    function _claim(ImpactLedger l, address who, uint256 id) internal returns (uint256 rec) {
        vm.prank(who);
        (, rec) = l.claimRec(id, who);
    }

    function _afterWindow() internal {
        vm.warp(vm.getBlockTimestamp() + 3 days + 1);
    }

    // ------------------------------------------------------------ N1

    // N1: una cuenta con ATTESTER+CHALLENGER ya no puede impugnar una atestación ajena y re-atestarse al tope.
    function test_N1_DualRoleCannotAttestNorChallenge() public {
        uint256 id = _certifiedProduct(seller);
        vm.expectRevert(ImpactLedger.AttesterIsChallenger.selector);
        _att(ledger, dual, id, 16_000);

        _att(ledger, verifier, id, 1_000); // atestación honesta
        vm.expectRevert(ImpactLedger.ChallengerIsAttester.selector);
        _chal(ledger, dual, id);

        _afterWindow();
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 1_000, "la atestacion honesta se mantiene");
        assertFalse(ledger.challengedAttester(id, verifier));
    }

    // N1: quien impugnó un pasaporte no puede atestarlo después, aunque haya cambiado de rol.
    function test_N1_FormerChallengerCannotAttestThePassport() public {
        uint256 id = _certifiedProduct(seller);
        _att(ledger, verifier, id, 1_000);
        _chal(ledger, challenger, id);
        assertTrue(ledger.challengedBy(id, challenger));

        bytes32 cr = ledger.CHALLENGER_ROLE();
        bytes32 ar = ledger.ATTESTER_ROLE();
        vm.startPrank(admin);
        ledger.revokeRole(cr, challenger);
        ledger.grantRole(ar, challenger);
        vm.stopPrank();
        vm.expectRevert(ImpactLedger.FormerChallenger.selector);
        _att(ledger, challenger, id, 16_000);

        // En otro pasaporte sí puede atestar, y otro atestador puede re-atestar éste.
        uint256 other = _certifiedProduct(seller);
        _att(ledger, challenger, other, 1_000);
        _att(ledger, a2, id, 1_000);
        assertEq(ledger.attestationOf(id).attester, a2);
    }

    // ------------------------------------------------------------ N2

    // N2: la censura por impugnaciones ya no es permanente: el admin (Timelock/comité) puede apelar.
    function test_N2_AdminCanResetChallengesAndPardon() public {
        uint256 id = _certifiedProduct(seller);
        address[3] memory at = [verifier, a2, a3];
        for (uint256 i; i < 3; ++i) {
            _att(ledger, at[i], id, 1_000);
            _chal(ledger, challenger, id);
        }
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.TooManyChallenges.selector, id));
        _att(ledger, a4, id, 1_000);

        bytes32 adminRole = ledger.DEFAULT_ADMIN_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, challenger, adminRole
            )
        );
        vm.prank(challenger);
        ledger.resetChallenges(id);

        vm.expectEmit(address(ledger));
        emit ImpactLedger.ChallengesReset(id, admin);
        vm.prank(admin);
        ledger.resetChallenges(id);
        assertEq(ledger.attestationOf(id).challenges, 0);

        _att(ledger, a4, id, 1_000);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotRevoked.selector, id));
        vm.prank(admin);
        ledger.resetChallenges(id); // sólo sobre `Revoked`
        _chal(ledger, challenger, id);

        // El atestador impugnado no puede volver hasta que se le rehabilite en ese pasaporte.
        vm.expectRevert(ImpactLedger.ChallengedAttester.selector);
        _att(ledger, verifier, id, 1_000);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, adminRole
            )
        );
        vm.prank(stranger);
        ledger.pardon(id, verifier);
        vm.expectEmit(address(ledger));
        emit ImpactLedger.Pardoned(id, verifier, admin);
        vm.prank(admin);
        ledger.pardon(id, verifier);
        assertFalse(ledger.challengedAttester(id, verifier));
        vm.expectRevert(ImpactLedger.NotChallenged.selector);
        vm.prank(admin);
        ledger.pardon(id, verifier);

        _att(ledger, verifier, id, 1_000);
        assertEq(ledger.attestationOf(id).attempt, 5);
        _afterWindow();
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 1_000);
    }

    // ------------------------------------------------------------ N3

    // N3: revocar el rol a un atestador comprometido neutraliza sus atestaciones pendientes.
    function test_N3_RevokedAttesterCannotFinalizeAndCanBeVoided() public {
        uint256 id = _certifiedProduct(seller);
        _att(ledger, a2, id, 16_000);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.StillCertified.selector, id));
        ledger.voidAttestation(id);

        bytes32 ar = ledger.ATTESTER_ROLE();
        vm.prank(admin);
        ledger.revokeRole(ar, a2);
        _afterWindow();
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AttesterRevoked.selector, id));
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 0);

        vm.expectEmit(address(ledger));
        emit ImpactLedger.Voided(id, stranger, a2, 1);
        vm.prank(stranger);
        ledger.voidAttestation(id);
        ImpactLedger.Attestation memory a = ledger.attestationOf(id);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Revoked));
        assertEq(a.challenges, 0, "anular no cuenta como impugnacion");
        assertFalse(ledger.challengedAttester(id, a2));

        // Otro atestador puede atestar el pasaporte (sigue certificado).
        _att(ledger, a3, id, 1_000);
        assertEq(ledger.attestationOf(id).attempt, 2);
    }

    // ------------------------------------------------------------ N4

    // N4: no existe `pointsInEpoch` (colisionaba al cambiar `epochLength`); `Finalized` lleva la versión con que se
    //     atestó y el timestamp del bloque, para que el backend derive épocas.
    function test_N4_NoPointsInEpochAndFinalizedCarriesTimestamp() public {
        (bool ok,) =
            address(ledger).staticcall(abi.encodeWithSignature("pointsInEpoch(uint256,address)", 0, seller));
        assertFalse(ok, "pointsInEpoch eliminado");

        vm.warp(400 days);
        uint256 id = _certifiedProduct(seller);
        _att(ledger, verifier, id, 1_000); // versión 1
        RuleBook.Params memory p = rules.paramsOf(1);
        p.epochLength = 1 days;
        vm.prank(admin);
        rules.publish(DOC, "v", p); // versión 2, vigente al finalizar
        _afterWindow();
        vm.expectEmit(address(ledger));
        emit ImpactLedger.Finalized(id, manufacturer, 1_000, 1, vm.getBlockTimestamp());
        ledger.finalize(id);
    }

    // ------------------------------------------------------------ N5

    // N5: sin deuda latente: los puntos finalizados con la emisión apagada se convierten a la tasa vigente al
    //     reclamar; la gobernanza puede recortarla o apagarla.
    function test_N5_RateIsAppliedAtClaimTime() public {
        uint256 id = _certifiedProduct(seller);
        _att(ledger, verifier, id, 16_000); // v1: tasa 1e15, presupuesto 0
        _afterWindow();
        ledger.finalize(id);
        assertEq(ledger.pointsUnclaimed(id), 16_000);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ledger, manufacturer, id);

        _pub(0, 100 ether, 10_000); // presupuesto encendido, tasa apagada: no se emite nada
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ledger, manufacturer, id);
        assertEq(ledger.pointsUnclaimed(id), 16_000);

        _pub(1e14, 100 ether, 10_000); // tasa recortada a la décima parte
        assertEq(_claim(ledger, manufacturer, id), 1.6 ether, "16.000 x 1e14, no 16 REC a la tasa vieja");
        assertEq(ledger.pointsUnclaimed(id), 0);
        assertEq(token.balanceOf(manufacturer, REC), 1.6 ether);
    }

    // N5: si el presupuesto no alcanza, se convierte la parte que cabe (hacia abajo) y el resto queda pendiente.
    function test_N5_PartialConversionRoundsDown() public {
        uint256 id = _certifiedProduct(seller);
        _att(ledger, verifier, id, 16_000);
        _afterWindow();
        ledger.finalize(id);
        _pub(3e15, 10 ether, 10_000);
        vm.prank(manufacturer);
        (uint256 pts, uint256 rec) = ledger.claimRec(id, manufacturer);
        assertEq(pts, 3_333, "10e18 / 3e15 hacia abajo");
        assertEq(rec, 9.999 ether);
        assertEq(ledger.pointsUnclaimed(id), 12_667);
        assertEq(ledger.windowSpent(), 9.999 ether);
        // Queda 0,001 REC de presupuesto: no alcanza para un punto (0,003 REC).
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ledger, manufacturer, id);
        assertEq(ledger.pointsOf(manufacturer), 16_000, "convertir no cambia los puntos acreditados");
    }

    // ------------------------------------------------------------ N6

    // N6: quien reclama primero ya no agota la ventana: cada productor cobra hasta `producerCapBps` del presupuesto.
    function test_N6_ProducerCapSharesTheWindow() public {
        _pub(1e15, 10 ether, 2_500); // tope 2,5 REC por productor y ventana
        _att(ml, verifier, 1, 16_000_000);
        _att(ml, verifier, 2, 1_000);
        _afterWindow();
        ml.finalize(1);
        ml.finalize(2);

        assertEq(_claim(ml, prodA, 1), 2.5 ether);
        uint256 start = ml.windowStart();
        assertEq(ml.spentByProducer(start, prodA), 2.5 ether);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ml, prodA, 1);
        assertEq(_claim(ml, prodB, 2), 1 ether, "B cobra aunque A tenga saldo de sobra");
        assertEq(ml.windowSpent(), 3.5 ether);

        // La gobernanza baja el tope a mitad de ventana por debajo de lo gastado: revierte limpio, sin underflow.
        _pub(1e15, 10 ether, 1_000);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ml, prodA, 1);

        // Ventana siguiente: el gasto por productor se reinicia.
        vm.warp(start + 7 days);
        assertEq(_claim(ml, prodA, 1), 1 ether);
        assertEq(ml.spentByProducer(ml.windowStart(), prodA), 1 ether);
        assertEq(ml.spentByProducer(start, prodA), 2.5 ether, "la ventana anterior queda como registro");
    }

    // N6: bajar el presupuesto a mitad de ventana por debajo de lo gastado revierte limpio; subirlo emite la
    //     diferencia en la misma ventana.
    function test_N6_BudgetChangeMidWindow() public {
        _pub(1e15, 10 ether, 10_000);
        _att(ml, verifier, 1, 8_000);
        _att(ml, verifier, 2, 16_000);
        _afterWindow();
        ml.finalize(1);
        ml.finalize(2);
        assertEq(_claim(ml, prodA, 1), 8 ether);
        _pub(1e15, 5 ether, 10_000);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ml, prodB, 2);
        _pub(1e15, 1_000_000 ether, 10_000);
        assertEq(_claim(ml, prodB, 2), 16 ether);
        assertEq(ml.windowSpent(), 24 ether);
    }

    // ------------------------------------------------------------ N7

    // N7: el productor elige el destino del REC: un productor-contrato sin receptor ERC-1155 ya no lo pierde.
    function test_N7_ProducerChoosesRecipient() public {
        NoReceiverProducer c = new NoReceiverProducer();
        mp.set(7, address(c));
        _pub(1e15, 100 ether, 10_000);
        _att(ml, verifier, 7, 1_000);
        _afterWindow();
        ml.finalize(7);

        vm.expectRevert(ImpactLedger.RecMintFailed.selector);
        c.claim(ml, 7, address(c));
        vm.expectRevert(ImpactLedger.ZeroAddress.selector);
        c.claim(ml, 7, address(0));
        vm.expectRevert(ImpactLedger.NotProducer.selector);
        vm.prank(stranger);
        ml.claimRec(7, stranger);
        assertEq(ml.pointsUnclaimed(7), 1_000);

        address vault = makeAddr("vault");
        vm.expectEmit(address(ml));
        emit ImpactLedger.RecClaimed(7, address(c), vault, 1_000, 1 ether, 0);
        assertEq(c.claim(ml, 7, vault), 1 ether);
        assertEq(token.balanceOf(vault, REC), 1 ether);
        assertEq(token.balanceOf(address(c), REC), 0);
    }

    // ------------------------------------------------------------ N8

    // N8: `maxPointsPerKg` tiene tope duro en `RuleBook` y el libro lo respeta en el borde.
    function test_N8_MaxPointsPerKgIsBounded() public {
        RuleBook.Params memory p = rules.paramsOf(1);
        p.maxPointsPerKg = type(uint64).max;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 20));
        vm.prank(admin);
        rules.publish(DOC, "v", p);
        p.maxPointsPerKg = rules.MAX_POINTS_PER_KG() + 1;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 20));
        vm.prank(admin);
        rules.publish(DOC, "v", p);

        p.maxPointsPerKg = rules.MAX_POINTS_PER_KG();
        vm.prank(admin);
        rules.publish(DOC, "v", p);
        uint256 id = _certifiedProduct(seller); // 8 kg reciclados
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.PointsAboveCap.selector, 800_001, 800_000));
        _att(ledger, verifier, id, 800_001);
        _att(ledger, verifier, id, 800_000);
        assertEq(ledger.attestationOf(id).points, 800_000);
    }

    // ------------------------------------------------------------ N9

    // N9: los eventos llevan lo que el backend necesita sin releer: atestador e intento en `Challenged` y `Voided`,
    //     versión y timestamp en `Finalized`, destino y puntos en `RecClaimed`.
    function test_N9_EventsCarryAttesterAttemptAndAmounts() public {
        _pub(1e15, 10 ether, 10_000); // versión 2
        _att(ml, verifier, 1, 4_000);
        vm.expectEmit(address(ml));
        emit ImpactLedger.Challenged(1, challenger, verifier, 1, bytes32(uint256(2)), "x");
        _chal(ml, challenger, 1);

        _att(ml, a2, 1, 3_000); // intento 2
        mp.setStatus(1, 3); // pasaporte revocado
        vm.expectEmit(address(ml));
        emit ImpactLedger.Voided(1, stranger, a2, 2);
        vm.prank(stranger);
        ml.voidAttestation(1);

        mp.setStatus(1, 1); // re-certificado (sólo en el simulado)
        _att(ml, a3, 1, 12_000); // intento 3
        _afterWindow();
        vm.expectEmit(address(ml));
        emit ImpactLedger.Finalized(1, prodA, 12_000, 2, vm.getBlockTimestamp());
        ml.finalize(1);

        address to = makeAddr("to");
        vm.expectEmit(address(ml));
        emit ImpactLedger.RecClaimed(1, prodA, to, 10_000, 10 ether, 2_000);
        vm.prank(prodA);
        ml.claimRec(1, to);
    }

    // ------------------------------------------------------------ N10 (fuzz)

    // N10: sin pausa propia (freno = presupuesto 0 o pausar el token). Con cualquier secuencia de tiempos y
    //      duraciones, lo emitido en la ventana nunca supera el presupuesto ni el tope por productor.
    function testFuzz_N10_WindowAndProducerCapsHold(uint64 dt1, uint64 dt2, uint64 len, uint16 capBps)
        public
    {
        capBps = uint16(bound(capBps, 1, 10_000));
        RuleBook.Params memory p = rules.paramsOf(1);
        p.recPerPointE18 = 1e15;
        p.epochRecBudget = 10 ether;
        p.epochLength = uint64(bound(len, 1 days, 90 days));
        p.producerCapBps = capBps;
        vm.prank(admin);
        rules.publish(DOC, "v", p);
        uint256 cap = uint256(10 ether) * capBps / 10_000;
        for (uint256 i = 3; i <= 5; ++i) {
            mp.set(i, prodA);
            _att(ml, verifier, i, 16_000);
        }
        _afterWindow();
        ml.finalize(3);
        ml.finalize(4);
        ml.finalize(5);
        uint256[3] memory dts = [uint256(0), bound(dt1, 0, 200 days), bound(dt2, 0, 200 days)];
        for (uint256 i; i < 3; ++i) {
            vm.warp(vm.getBlockTimestamp() + dts[i]);
            vm.prank(prodA);
            try ml.claimRec(3 + i, prodA) {} catch {}
            assertLe(ml.windowSpent(), 10 ether);
            assertLe(ml.spentByProducer(ml.windowStart(), prodA), cap);
        }
        uint256 unclaimed = ml.pointsUnclaimed(3) + ml.pointsUnclaimed(4) + ml.pointsUnclaimed(5);
        assertEq(unclaimed + token.balanceOf(prodA, REC) / 1e15, 48_000);
    }
}
