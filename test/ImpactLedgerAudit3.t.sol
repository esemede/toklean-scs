// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {ImpactLedgerReauditTest} from "./ImpactLedgerReaudit.t.sol";
import {RuleBook} from "../src/community/RuleBook.sol";
import {ImpactLedger} from "../src/community/ImpactLedger.sol";

/// @dev Destino de `claimRec` que reentra al recibir el REC: a `claimRec` (debe fallar) o a `finalize` de otro
///      pasaporte (permitido e inocuo).
contract ReenteringRecipient {
    ImpactLedger internal immutable LEDGER;
    uint256 internal immutable ID;
    uint256 internal immutable OTHER;

    constructor(ImpactLedger l_, uint256 id_, uint256 other_) {
        LEDGER = l_;
        ID = id_;
        OTHER = other_;
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4) {
        if (OTHER != 0) LEDGER.finalize(OTHER);
        else LEDGER.claimRec(ID, address(this));
        return this.onERC1155Received.selector;
    }
}

/// @notice Regresiones de la tercera revisión de `ciberseguridad` (sobre el commit aef67ff): A2 (desborde de
///         `attempt`), A5/A6 (frontera y parámetros de la ventana de emisión, documentados), A7 (`WindowOpened`) y
///         las comprobaciones de N1-N8 de esa revisión.
contract ImpactLedgerAudit3Test is ImpactLedgerReauditTest {
    uint256 internal constant CAP_PTS = 2_000 * 8_000; // tope de la v1 con 8 t recicladas

    event WindowOpened(uint64 start, uint64 length);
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

    function _finalized(uint256 id, uint256 pts) internal {
        _att(ml, verifier, id, pts);
        _afterWindow();
        ml.finalize(id);
    }

    function _windowOpenedCount() internal view returns (uint256 n) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter == address(ml) && logs[i].topics[0] == WindowOpened.selector) ++n;
        }
    }

    // ------------------------------------------------------------ A2

    // A2: con `attempt` uint8, 255 ciclos atestar/anular desbordaban el intento 256 y bloqueaban el pasaporte.
    //     Con uint16 el intento 256 (y siguientes) se atesta y finaliza con normalidad.
    function test_A2_AttemptNoLongerOverflowsAt256() public {
        bytes32 role = ml.ATTESTER_ROLE();
        for (uint256 i; i < 255; ++i) {
            _att(ml, verifier, 1, 1);
            vm.prank(admin);
            ml.revokeRole(role, verifier);
            ml.voidAttestation(1);
            vm.prank(admin);
            ml.grantRole(role, verifier);
        }
        assertEq(ml.attestationOf(1).attempt, 255);

        vm.expectEmit(address(ml));
        emit Attested(1, prodA, a2, 1, rules.activeVersion(), 256, bytes32(uint256(1)), "u");
        _att(ml, a2, 1, 1);
        assertEq(ml.attestationOf(1).attempt, 256);

        _chal(ml, challenger, 1);
        _att(ml, a3, 1, 7);
        ImpactLedger.Attestation memory a = ml.attestationOf(1);
        assertEq(a.attempt, 257);
        assertEq(a.challenges, 1, "challenges no se mezcla con attempt en el slot");
        assertEq(a.attester, a3);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Pending));
        // Empaquetado: el struct sigue en 3 slots; el 2.º = attester (160 b) | status (8) | attempt (16) | challenges (8).
        bytes32 base = keccak256(abi.encode(uint256(1), uint256(2))); // `_attestations` está en el slot 2
        uint256 packed = uint256(vm.load(address(ml), bytes32(uint256(base) + 1)));
        assertEq(address(uint160(packed)), a3);
        assertEq((packed >> 160) & 0xff, uint256(ImpactLedger.Status.Pending));
        assertEq((packed >> 168) & 0xffff, 257);
        assertEq((packed >> 184) & 0xff, 1);
        assertEq(packed >> 192, 0);
        assertEq(uint256(vm.load(address(ml), bytes32(uint256(base) + 2))), 7, "points en el 3.er slot");
        _afterWindow();
        ml.finalize(1);
        assertEq(ml.pointsOf(prodA), 7);
    }

    // ------------------------------------------------------------ A7

    // A7: `WindowOpened(start, length)` se emite al abrir cada ventana, una sola vez por ventana, con el
    //     `epochLength` vigente al abrirla.
    function test_A7_WindowOpenedOncePerWindowWithValues() public {
        _att(ml, verifier, 1, CAP_PTS);
        _att(ml, verifier, 2, CAP_PTS);
        _afterWindow();
        ml.finalize(1);
        ml.finalize(2);
        _pub(1e15, 1000 ether, 2_500);
        uint64 len = rules.paramsOf(rules.activeVersion()).epochLength;

        uint64 t0 = uint64(vm.getBlockTimestamp());
        vm.expectEmit(address(ml));
        emit WindowOpened(t0, len);
        _claim(ml, prodA, 1);
        assertEq(ml.windowStart(), t0);
        assertEq(ml.windowLength(), len);

        // Más reclamos en la misma ventana (otro productor, el mismo agotado, el último segundo): ningún evento.
        vm.recordLogs();
        vm.warp(t0 + 1 hours);
        _claim(ml, prodB, 2);
        vm.prank(prodA);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        ml.claimRec(1, prodA);
        vm.warp(t0 + len - 1);
        vm.prank(prodA);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        ml.claimRec(1, prodA);
        assertEq(_windowOpenedCount(), 0);

        // La gobernanza cambia la duración: la nueva ventana se abre con ella y emite una sola vez.
        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        p.epochLength = 14 days;
        vm.prank(admin);
        rules.publish(DOC, "v", p);
        uint64 t1 = t0 + len;
        vm.warp(t1);
        vm.recordLogs();
        _claim(ml, prodA, 1);
        _claim(ml, prodB, 2);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 n;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter == address(ml) && logs[i].topics[0] == WindowOpened.selector) {
                ++n;
                (uint64 s, uint64 l) = abi.decode(logs[i].data, (uint64, uint64));
                assertEq(s, t1);
                assertEq(l, 14 days);
            }
        }
        assertEq(n, 1);
        assertEq(ml.windowLength(), 14 days);
    }

    // A7: un reclamo que revierte (presupuesto 0) no abre ventana: el `WindowOpened` se revierte con él.
    //     (Se comprueba el estado: `vm.recordLogs` también registra logs de llamadas revertidas.)
    function test_A7_BudgetZeroOpensNoWindow() public {
        _finalized(1, CAP_PTS);
        vm.prank(prodA);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        ml.claimRec(1, prodA);
        assertEq(ml.windowStart(), 0);
        assertEq(ml.windowLength(), 0);
        assertEq(ml.pointsOf(prodA), CAP_PTS, "los puntos se acreditan aunque el presupuesto sea 0");
    }

    // ------------------------------------------------------------ A5 / A6 (comportamiento documentado)

    // A5: varios destinos `to` no eluden el tope por productor. La ventana es fija: en su frontera el productor
    //     cobra su tope dos veces en segundos (aceptado y documentado; si la ventana pasa a ser deslizante, cambia
    //     esta prueba).
    function test_A5_MultipleRecipientsAndWindowBoundary() public {
        _finalized(1, CAP_PTS);
        _pub(1e15, 1000 ether, 2_500); // tope por productor: 250 REC
        vm.prank(prodA);
        (, uint256 r1) = ml.claimRec(1, makeAddr("x"));
        assertEq(r1, 250 ether);
        vm.prank(prodA);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        ml.claimRec(1, makeAddr("y"));

        vm.warp(ml.windowStart() + ml.windowLength()); // primer segundo de la ventana siguiente
        vm.prank(prodA);
        (, uint256 r2) = ml.claimRec(1, makeAddr("y"));
        assertEq(r1 + r2, 500 ether);
    }

    // A6: en una ventana abierta rigen el presupuesto y el tope vigentes, con la duración con que se abrió.
    function test_A6_OpenWindowUsesCurrentCapWithOriginalLength() public {
        _finalized(1, CAP_PTS);
        _pub(1e15, 1000 ether, 1_000);
        _claim(ml, prodA, 1); // 100 REC; ventana de 7 días
        RuleBook.Params memory p = rules.paramsOf(rules.activeVersion());
        p.epochLength = 90 days;
        p.producerCapBps = 10_000;
        vm.prank(admin);
        rules.publish(DOC, "v", p);
        assertEq(_claim(ml, prodA, 1), 900 ether, "tope nuevo en la misma ventana");
        assertEq(ml.windowLength(), 7 days, "la duracion no cambia");
    }

    // ------------------------------------------------------------ N1, N2, N3

    // N1: doble rol bloqueado en ambos sentidos; quien impugnó no puede atestar aunque cambie de rol.
    function test_A3_N1_DualRoleAndFormerChallenger() public {
        _att(ml, verifier, 1, 100);
        vm.prank(dual);
        vm.expectRevert(ImpactLedger.ChallengerIsAttester.selector);
        ml.challenge(1, 0, "");
        _chal(ml, challenger, 1);
        vm.prank(dual);
        vm.expectRevert(ImpactLedger.AttesterIsChallenger.selector);
        ml.attest(1, CAP_PTS, 0, "");
        vm.startPrank(admin);
        ml.revokeRole(ml.CHALLENGER_ROLE(), challenger);
        ml.grantRole(ml.ATTESTER_ROLE(), challenger);
        vm.stopPrank();
        vm.prank(challenger);
        vm.expectRevert(ImpactLedger.FormerChallenger.selector);
        ml.attest(1, CAP_PTS, 0, "");
    }

    // N2: sólo `DEFAULT_ADMIN_ROLE` del libro apela (ni impugnador, ni atestador, ni gobernador del RuleBook).
    function test_A3_N2_OnlyAdminAppeals() public {
        _att(ml, verifier, 1, 100);
        _chal(ml, challenger, 1);
        address gov = makeAddr("gov");
        bytes32 govRole = rules.GOVERNOR_ROLE();
        vm.prank(admin);
        rules.grantRole(govRole, gov);
        address[3] memory who = [challenger, verifier, gov];
        for (uint256 i; i < 3; ++i) {
            vm.prank(who[i]);
            vm.expectRevert();
            ml.resetChallenges(1);
            vm.prank(who[i]);
            vm.expectRevert();
            ml.pardon(1, verifier);
        }
    }

    // N3: si se retira el rol al atestador, cualquiera anula su atestación ya finalizable; no marca al atestador.
    function test_A3_N3_RoleRotationLetsAnyoneVoidFinalizable() public {
        _att(ml, verifier, 1, 100);
        _afterWindow();
        bytes32 role = ml.ATTESTER_ROLE();
        vm.prank(admin);
        ml.revokeRole(role, verifier);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AttesterRevoked.selector, 1));
        ml.finalize(1);
        vm.prank(makeAddr("anyone"));
        ml.voidAttestation(1);
        vm.prank(admin);
        ml.grantRole(role, verifier);
        assertEq(uint8(ml.attestationOf(1).status), uint8(ImpactLedger.Status.Revoked));
        assertEq(ml.pointsOf(prodA), 0);
        _att(ml, verifier, 1, 100);
        assertEq(ml.attestationOf(1).attempt, 2);
    }

    // N2: `MAX_CHALLENGES` acota impugnaciones por ronda; la apelación del admin abre rondas nuevas.
    function test_A3_MaxChallengesResettableByAppeal() public {
        address[4] memory att = [verifier, a2, a3, a4];
        uint256 n;
        for (uint256 r; r < 2; ++r) {
            for (uint256 i; i < ml.MAX_CHALLENGES(); ++i) {
                address at = att[(n++) % 4];
                if (ml.challengedAttester(1, at)) {
                    vm.prank(admin);
                    ml.pardon(1, at);
                }
                _att(ml, at, 1, 1);
                _chal(ml, challenger, 1);
            }
            vm.prank(a4);
            vm.expectRevert(abi.encodeWithSelector(ImpactLedger.TooManyChallenges.selector, 1));
            ml.attest(1, 1, 0, "");
            vm.prank(admin);
            ml.resetChallenges(1);
        }
        assertEq(ml.attestationOf(1).attempt, 6);
    }

    // ------------------------------------------------------------ N5, N7, N8

    // N5: con tasas, presupuestos y topes arbitrarios, los reclamos parciales y repetidos nunca cobran de más.
    function testFuzz_A3_N5_NoOverclaim(uint128 rate1, uint128 rate2, uint128 budget, uint16 cap, uint32 pts)
        public
    {
        rate1 = uint128(bound(rate1, 0, 1 ether));
        rate2 = uint128(bound(rate2, 0, 1 ether));
        budget = uint128(bound(budget, 0, 1_000_000 ether));
        cap = uint16(bound(cap, 1, 10_000));
        pts = uint32(bound(pts, 1, CAP_PTS));
        _finalized(1, pts);
        _pub(rate1, budget, cap);
        uint256 minted;
        uint256 conv;
        for (uint256 i; i < 6; ++i) {
            if (i == 3) _pub(rate2, budget, cap);
            if (ml.pointsUnclaimed(1) == 0) break;
            vm.prank(prodA);
            try ml.claimRec(1, prodA) returns (uint256 p, uint256 r) {
                minted += r;
                conv += p;
                assertEq(r, p * (i < 3 ? rate1 : rate2));
            } catch {}
            vm.warp(vm.getBlockTimestamp() + 4 days);
        }
        assertEq(conv + ml.pointsUnclaimed(1), pts);
        assertEq(ml.pointsOf(prodA), pts);
        assertEq(token.balanceOf(prodA, token.REC()), minted);
    }

    // N7: un destino que reentra a `claimRec` hace revertir el reclamo; la reentrada a `finalize` de otro
    //     pasaporte es inocua; sólo el productor reclama.
    function test_A3_N7_ReentryViaRecipient() public {
        _finalized(1, CAP_PTS);
        _pub(1e15, 1000 ether, 10_000);
        ReenteringRecipient re = new ReenteringRecipient(ml, 1, 0);
        vm.prank(prodA);
        vm.expectRevert(ImpactLedger.RecMintFailed.selector);
        ml.claimRec(1, address(re));

        _att(ml, verifier, 2, 10);
        _afterWindow();
        ReenteringRecipient re2 = new ReenteringRecipient(ml, 1, 2);
        vm.prank(prodA);
        ml.claimRec(1, address(re2));
        assertEq(ml.pointsOf(prodB), 10);
        vm.prank(prodB);
        vm.expectRevert(ImpactLedger.NotProducer.selector);
        ml.claimRec(1, prodB);
    }

    // N8: límites duros de `maxPointsPerKg` y `producerCapBps` en el RuleBook.
    function test_A3_N8_ParamBounds() public {
        RuleBook.Params memory p = rules.paramsOf(1);
        p.maxPointsPerKg = 100_001;
        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 20));
        rules.publish(DOC, "v", p);
        p.maxPointsPerKg = 100_000;
        p.producerCapBps = 0;
        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 25));
        rules.publish(DOC, "v", p);
        p.producerCapBps = 10_001;
        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 25));
        rules.publish(DOC, "v", p);
    }
}
