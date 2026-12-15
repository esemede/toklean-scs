// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {MarketplaceBase} from "./MarketplaceBase.t.sol";
import {CircularProductNFT} from "../src/CircularProductNFT.sol";
import {RuleBook} from "../src/community/RuleBook.sol";
import {ImpactLedger, IImpactPassport} from "../src/community/ImpactLedger.sol";

contract ImpactLedgerTest is MarketplaceBase {
    RuleBook rules;
    ImpactLedger ledger;
    address challenger = makeAddr("challenger");

    bytes32 constant DOC = keccak256("reglas");
    bytes32 constant PROOF = keccak256("informe-de-puntos");
    string constant PROOF_URI = "ipfs://bafypuntos";

    uint64 constant WINDOW = 3 days;
    uint64 constant EPOCH = 7 days;
    uint128 constant BUDGET = 10 ether;
    uint128 constant RATE = 1e15; // 0,001 REC por punto
    uint256 constant CAP = 16_000; // 2.000 puntos/kg x 8 kg RECICLADOS del pasaporte de `_certifiedProduct`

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

    function setUp() public override {
        super.setUp();
        rules = new RuleBook(admin, DOC, "ipfs://reglas-v1");
        ledger = new ImpactLedger(token, IImpactPassport(address(products)), rules, admin);
        bytes32 attesterRole = ledger.ATTESTER_ROLE();
        bytes32 challengerRole = ledger.CHALLENGER_ROLE();
        bytes32 minter = token.MINTER_ROLE();
        vm.startPrank(admin);
        ledger.grantRole(attesterRole, verifier);
        ledger.grantRole(challengerRole, challenger);
        token.grantRole(minter, address(ledger));
        vm.stopPrank();
        // La versión 1 deja la emisión apagada: la 2 la activa con un presupuesto de prueba.
        _publish(RATE, BUDGET, WINDOW, EPOCH);
    }

    // ------------------------------------------------------------ helpers

    function _publish(uint128 rate, uint128 budget, uint64 window, uint64 epochLength) internal {
        RuleBook.Params memory p = rules.paramsOf(1);
        p.recPerPointE18 = rate;
        p.epochRecBudget = budget;
        p.challengeWindow = window;
        p.epochLength = epochLength;
        p.producerCapBps = 10_000; // un solo productor en estas pruebas; el tope por productor (N6) va aparte
        vm.prank(admin);
        rules.publish(DOC, "ipfs://reglas", p);
    }

    /// @dev Pasaporte fabricado pero sin certificar (estado `Declared`).
    function _declaredProduct() internal returns (uint256 tokenId) {
        uint256 batchId = _batchAtManufacturer(10_000);
        CircularProductNFT.MaterialInput[] memory inputs = new CircularProductNFT.MaterialInput[](1);
        inputs[0] = CircularProductNFT.MaterialInput({batchId: batchId, grams: 8_000});
        vm.prank(manufacturer);
        tokenId =
            products.manufacture(seller, "Banca sin certificar", 10_000, inputs, _energy(8000), _input(), 0);
    }

    function _attest(uint256 passportId, uint256 points) internal {
        vm.prank(verifier);
        ledger.attest(passportId, points, PROOF, PROOF_URI);
    }

    function _attested(uint256 points) internal returns (uint256 passportId) {
        passportId = _certifiedProduct(seller);
        _attest(passportId, points);
    }

    function _recOf(address who) internal view returns (uint256) {
        return token.balanceOf(who, REC);
    }

    function _claim(uint256 passportId) internal returns (uint256 rec) {
        vm.prank(manufacturer);
        (, rec) = ledger.claimRec(passportId, manufacturer);
    }

    // ------------------------------------------------------------ attest

    function test_AttestStoresAPendingAttestation() public {
        uint256 id = _certifiedProduct(seller);
        vm.expectEmit(address(ledger));
        emit Attested(id, manufacturer, verifier, 1_234, 2, 1, PROOF, PROOF_URI);
        _attest(id, 1_234);

        ImpactLedger.Attestation memory a = ledger.attestationOf(id);
        assertEq(a.producer, manufacturer, "el productor es el fabricante, no el titular");
        assertEq(a.attester, verifier);
        assertEq(a.points, 1_234);
        assertEq(a.ruleVersion, 2);
        assertEq(a.attestedAt, block.timestamp);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Pending));
        assertEq(a.attempt, 1);
        assertEq(a.challenges, 0);
        assertEq(ledger.pointsOf(manufacturer), 0, "atestar no suma puntos");
    }

    function test_RevertWhen_AttestWithoutRole() public {
        uint256 id = _certifiedProduct(seller);
        bytes32 role = ledger.ATTESTER_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, role)
        );
        vm.prank(stranger);
        ledger.attest(id, 100, PROOF, PROOF_URI);
    }

    function test_RevertWhen_PassportNotCertified() public {
        uint256 id = _declaredProduct();
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotCertified.selector, id));
        _attest(id, 100);

        // Revocado por el auditor del pasaporte: tampoco.
        uint256 revoked = _certifiedProduct(seller);
        vm.prank(verifier);
        products.certify(revoked, false, EV, URI);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotCertified.selector, revoked));
        _attest(revoked, 100);
    }

    function test_RevertWhen_ManufacturerAttestsItself() public {
        uint256 id = _certifiedProduct(seller);
        bytes32 role = ledger.ATTESTER_ROLE();
        vm.prank(admin);
        ledger.grantRole(role, manufacturer);
        vm.expectRevert(ImpactLedger.SelfAttestation.selector);
        vm.prank(manufacturer);
        ledger.attest(id, 100, PROOF, PROOF_URI);
    }

    function test_RevertWhen_AttestedTwice() public {
        uint256 id = _attested(100);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AlreadyAttested.selector, id));
        _attest(id, 200);

        // Una atestación finalizada es definitiva: el pasaporte ya no puede volver a sumar.
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AlreadyAttested.selector, id));
        _attest(id, 200);
    }

    function test_PointsCapDependsOnRecycledMassAndActiveRules() public {
        uint256 id = _certifiedProduct(seller);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.PointsAboveCap.selector, CAP + 1, CAP));
        _attest(id, CAP + 1);
        vm.expectRevert(ImpactLedger.ZeroPoints.selector);
        _attest(id, 0);
        _attest(id, CAP);
        assertEq(ledger.attestationOf(id).points, CAP);

        // Una versión nueva con tope menor se aplica a las atestaciones siguientes.
        RuleBook.Params memory p = rules.paramsOf(2);
        p.maxPointsPerKg = 100;
        vm.prank(admin);
        rules.publish(DOC, "", p);
        uint256 other = _certifiedProduct(seller);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.PointsAboveCap.selector, 801, 800));
        _attest(other, 801);
    }

    // ------------------------------------------------------------ challenge

    function test_ChallengeOnTheLastSecondRevokes() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW);
        vm.expectEmit(address(ledger));
        emit Challenged(id, challenger, verifier, 1, EV, URI);
        vm.prank(challenger);
        ledger.challenge(id, EV, URI);
        assertEq(uint8(ledger.attestationOf(id).status), uint8(ImpactLedger.Status.Revoked));

        vm.warp(block.timestamp + 30 days);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 0);
        assertEq(_recOf(manufacturer), 0);
    }

    function test_RevertWhen_ChallengeAfterWindow() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.ChallengeWindowClosed.selector, id));
        vm.prank(challenger);
        ledger.challenge(id, EV, URI);
    }

    function test_RevertWhen_ChallengeWithoutRoleOrTwice() public {
        uint256 id = _attested(5_000);
        bytes32 role = ledger.CHALLENGER_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, verifier, role)
        );
        vm.prank(verifier);
        ledger.challenge(id, EV, URI);

        vm.prank(challenger);
        ledger.challenge(id, EV, URI);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        vm.prank(challenger);
        ledger.challenge(id, EV, URI);

        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, 999));
        vm.prank(challenger);
        ledger.challenge(999, EV, URI);
    }

    // ------------------------------------------------------------ finalize

    function test_RevertWhen_FinalizeBeforeWindowEnds() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.ChallengeWindowOpen.selector, id));
        ledger.finalize(id);
    }

    function test_FinalizeCreditsPointsAndLeavesThemToConvert() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        vm.expectEmit(address(ledger));
        emit Finalized(id, manufacturer, 5_000, 2, block.timestamp);
        vm.prank(stranger); // cualquiera puede finalizar
        ledger.finalize(id);

        assertEq(uint8(ledger.attestationOf(id).status), uint8(ImpactLedger.Status.Final));
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.pointsUnclaimed(id), 5_000);
        assertEq(_recOf(manufacturer), 0, "finalizar no emite REC");
        assertEq(ledger.pointsOf(seller), 0, "el titular del NFT no recibe los puntos del productor");
        assertEq(ledger.pointsOf(stranger), 0);

        vm.expectEmit(address(ledger));
        emit RecClaimed(id, manufacturer, manufacturer, 5_000, 5 ether, 0);
        assertEq(_claim(id), 5 ether);
        assertEq(_recOf(manufacturer), 5 ether);
        assertEq(ledger.pointsUnclaimed(id), 0);
        assertEq(ledger.pointsOf(manufacturer), 5_000, "convertir no resta puntos");
        assertEq(ledger.windowSpent(), 5 ether);
        assertEq(ledger.windowStart(), block.timestamp);
        assertEq(ledger.windowLength(), EPOCH);

        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NothingToClaim.selector, id));
        _claim(id);
    }

    function test_RevertWhen_FinalizeTwice() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.pointsUnclaimed(id), 5_000);
    }

    function test_RevertWhen_PassportRevokedBeforeFinalize() public {
        uint256 id = _attested(5_000);
        vm.prank(verifier);
        products.certify(id, false, EV, URI);
        vm.warp(block.timestamp + WINDOW + 1);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotCertified.selector, id));
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 0);
    }

    function test_WindowBudgetCapsClaimsAndKeepsTheRestClaimable() public {
        // 4 atestaciones de 8.000 puntos = 8 REC cada una, con presupuesto de 10 REC por ventana.
        uint256[4] memory ids;
        for (uint256 i; i < 4; ++i) {
            ids[i] = _attested(8_000);
        }
        vm.warp(block.timestamp + WINDOW + 1);
        for (uint256 i; i < 4; ++i) {
            ledger.finalize(ids[i]);
        }
        assertEq(ledger.pointsOf(manufacturer), 32_000, "los puntos cuentan aunque no haya presupuesto");

        uint256 opened = vm.getBlockTimestamp();
        assertEq(_claim(ids[0]), 8 ether);
        assertEq(_claim(ids[1]), 2 ether, "solo hasta el presupuesto");
        assertEq(ledger.pointsUnclaimed(ids[1]), 6_000, "el resto sigue pendiente");
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ids[2]);
        assertEq(ledger.windowSpent(), BUDGET);

        // Un segundo antes del cierre la ventana sigue agotada.
        vm.warp(opened + EPOCH - 1);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        _claim(ids[2]);

        // Ventana siguiente: presupuesto nuevo, y lo pendiente se recupera.
        vm.warp(opened + EPOCH);
        assertEq(_claim(ids[1]), 6 ether);
        assertEq(_claim(ids[2]), 4 ether);
        assertEq(ledger.windowStart(), opened + EPOCH);
        assertEq(ledger.pointsUnclaimed(ids[2]), 4_000);
        assertEq(ledger.pointsUnclaimed(ids[3]), 8_000);
        assertEq(_recOf(manufacturer), 20 ether);
    }

    function test_RevertWhen_StrangerClaims() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        vm.expectRevert(ImpactLedger.NotProducer.selector);
        vm.prank(stranger);
        ledger.claimRec(id, stranger);
        vm.expectRevert(ImpactLedger.NotProducer.selector);
        vm.prank(seller); // el titular del NFT tampoco
        ledger.claimRec(id, seller);
        assertEq(ledger.pointsUnclaimed(id), 5_000);
    }

    function test_FailedMintKeepsRecClaimable() public {
        bytes32 minter = token.MINTER_ROLE();
        vm.prank(admin);
        token.revokeRole(minter, address(ledger));
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 5_000);

        vm.expectRevert(ImpactLedger.RecMintFailed.selector);
        _claim(id);
        assertEq(ledger.pointsUnclaimed(id), 5_000, "nada se pierde");
        assertEq(ledger.windowSpent(), 0, "el presupuesto no se consume");
        assertEq(_recOf(manufacturer), 0);

        vm.prank(admin);
        token.grantRole(minter, address(ledger));
        assertEq(_claim(id), 5 ether);
    }

    function test_VersionOneKeepsEmissionOff() public {
        RuleBook fresh = new RuleBook(admin, DOC, "ipfs://reglas-v1");
        ImpactLedger off = new ImpactLedger(token, IImpactPassport(address(products)), fresh, admin);
        bytes32 attesterRole = off.ATTESTER_ROLE();
        bytes32 minter = token.MINTER_ROLE();
        vm.startPrank(admin);
        off.grantRole(attesterRole, verifier);
        token.grantRole(minter, address(off));
        vm.stopPrank();

        uint256 id = _certifiedProduct(seller);
        vm.prank(verifier);
        off.attest(id, 5_000, PROOF, PROOF_URI);
        vm.warp(block.timestamp + 3 days + 1);
        off.finalize(id);
        assertEq(off.pointsOf(manufacturer), 5_000);
        assertEq(off.pointsUnclaimed(id), 5_000, "queda pendiente para cuando se encienda");
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector);
        vm.prank(manufacturer);
        off.claimRec(id, manufacturer);
        assertEq(_recOf(manufacturer), 0);
    }

    function test_WindowComesFromAttestationVersionAndRateFromClaimTime() public {
        uint256 id = _attested(5_000); // versión 2: ventana de 3 días
        _publish(0, BUDGET, 30 days, EPOCH); // versión 3: ventana de 30 días y tasa 0
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.pointsUnclaimed(id), 5_000);
        assertEq(ledger.attestationOf(id).ruleVersion, 2);
        vm.expectRevert(ImpactLedger.BudgetExhausted.selector); // tasa 0 al reclamar: no se convierte nada
        _claim(id);
        _publish(2e15, BUDGET, WINDOW, EPOCH); // versión 4: la tasa vigente al reclamar manda
        assertEq(_claim(id), 10 ether);
        assertEq(ledger.pointsUnclaimed(id), 0);
    }

    // ------------------------------------------------------------ fuzz

    /// @dev Con cualquier presupuesto, tasa y puntos, lo emitido en la ventana nunca supera el presupuesto y coincide
    ///      con el REC recibido; lo reclamado más lo pendiente es lo calculado al finalizar.
    function testFuzz_WindowBudgetIsNeverExceeded(uint128 budget, uint128 rate, uint256[3] memory pts)
        public
    {
        budget = uint128(bound(budget, 0, rules.MAX_EPOCH_REC_BUDGET()));
        rate = uint128(bound(rate, 0, rules.MAX_REC_PER_POINT()));
        _publish(rate, budget, WINDOW, EPOCH);

        uint256[3] memory ids;
        uint256 total;
        for (uint256 i; i < 3; ++i) {
            pts[i] = bound(pts[i], 1, CAP);
            total += pts[i];
            ids[i] = _attested(pts[i]);
        }
        assertEq(ledger.pointsOf(manufacturer), 0);

        vm.warp(block.timestamp + WINDOW + 1);
        uint256 minted;
        for (uint256 i; i < 3; ++i) {
            ledger.finalize(ids[i]);
            assertEq(ledger.pointsUnclaimed(ids[i]), pts[i]);
            vm.prank(manufacturer);
            try ledger.claimRec(ids[i], manufacturer) returns (uint256 conv, uint256 got) {
                assertEq(got, conv * rate);
                minted += got;
                assertEq(ledger.pointsUnclaimed(ids[i]), pts[i] - conv);
            } catch {
                assertEq(ledger.pointsUnclaimed(ids[i]), pts[i]);
            }
            assertLe(ledger.windowSpent(), budget);
        }
        assertEq(ledger.windowSpent(), minted);
        assertEq(_recOf(manufacturer), minted);
        assertEq(ledger.pointsOf(manufacturer), total);
    }

    // ------------------------------------------------------------ tamaño

    function test_DeployedSizeFitsTheGasBudget() public view {
        assertLt(address(ledger).code.length, 9_500, "ImpactLedger");
        assertLt(address(rules).code.length, 9_500, "RuleBook");
    }
}
