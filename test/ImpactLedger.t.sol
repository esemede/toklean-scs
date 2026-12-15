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
    uint256 constant CAP = 20_000; // 2.000 puntos/kg x 10 kg del pasaporte de `_certifiedProduct`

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

    // ------------------------------------------------------------ attest

    function test_AttestStoresAPendingAttestation() public {
        uint256 id = _certifiedProduct(seller);
        vm.expectEmit(address(ledger));
        emit Attested(id, manufacturer, verifier, 1_234, 2, PROOF, PROOF_URI);
        _attest(id, 1_234);

        ImpactLedger.Attestation memory a = ledger.attestationOf(id);
        assertEq(a.producer, manufacturer, "el productor es el fabricante, no el titular");
        assertEq(a.attester, verifier);
        assertEq(a.points, 1_234);
        assertEq(a.ruleVersion, 2);
        assertEq(a.attestedAt, block.timestamp);
        assertEq(uint8(a.status), uint8(ImpactLedger.Status.Pending));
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

        // Ni siquiera después de una impugnación: el pasaporte ya no puede volver a sumar.
        vm.prank(challenger);
        ledger.challenge(id, EV, URI);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.AlreadyAttested.selector, id));
        _attest(id, 200);
    }

    function test_PointsCapDependsOnMassAndActiveRules() public {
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
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.PointsAboveCap.selector, 1_001, 1_000));
        _attest(other, 1_001);
    }

    // ------------------------------------------------------------ challenge

    function test_ChallengeOnTheLastSecondRevokes() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW);
        vm.expectEmit(address(ledger));
        emit Challenged(id, challenger, EV, URI);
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

    function test_FinalizeCreditsPointsAndMintsRec() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        uint256 epoch = block.timestamp / EPOCH;
        vm.expectEmit(address(ledger));
        emit Finalized(id, manufacturer, 5_000, 5 ether);
        vm.prank(stranger); // cualquiera puede finalizar
        assertEq(ledger.finalize(id), 5 ether);

        assertEq(uint8(ledger.attestationOf(id).status), uint8(ImpactLedger.Status.Final));
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.pointsInEpoch(epoch, manufacturer), 5_000);
        assertEq(ledger.recMintedInEpoch(epoch), 5 ether);
        assertEq(_recOf(manufacturer), 5 ether);
        assertEq(ledger.pointsOf(seller), 0, "el titular del NFT no recibe los puntos del productor");
        assertEq(ledger.pointsOf(stranger), 0);
    }

    function test_RevertWhen_FinalizeTwice() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        ledger.finalize(id);
        vm.expectRevert(abi.encodeWithSelector(ImpactLedger.NotPending.selector, id));
        ledger.finalize(id);
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(_recOf(manufacturer), 5 ether);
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

    function test_EpochBudgetCapsRecAndResetsNextEpoch() public {
        // 4 atestaciones de 8.000 puntos = 8 REC cada una, con presupuesto de 10 REC por época.
        uint256[4] memory ids;
        for (uint256 i; i < 4; ++i) {
            ids[i] = _attested(8_000);
        }
        vm.warp(block.timestamp + WINDOW + 1);
        uint256 epoch = block.timestamp / EPOCH;
        assertEq(ledger.finalize(ids[0]), 8 ether);
        assertEq(ledger.finalize(ids[1]), 2 ether, "solo hasta el presupuesto");
        assertEq(ledger.finalize(ids[2]), 0, "presupuesto agotado");
        assertEq(ledger.recMintedInEpoch(epoch), BUDGET);
        assertEq(ledger.pointsOf(manufacturer), 24_000, "los puntos cuentan aunque no haya REC");
        assertEq(ledger.pointsInEpoch(epoch, manufacturer), 24_000);

        // Época siguiente: presupuesto nuevo. El REC no emitido antes no se recupera.
        vm.warp((epoch + 1) * EPOCH);
        assertEq(ledger.finalize(ids[3]), 8 ether);
        assertEq(ledger.recMintedInEpoch(epoch + 1), 8 ether);
        assertEq(ledger.pointsInEpoch(epoch + 1, manufacturer), 8_000);
        assertEq(ledger.pointsOf(manufacturer), 32_000);
        assertEq(_recOf(manufacturer), 18 ether);
    }

    function test_LedgerWithoutMinterRoleStillCreditsPoints() public {
        bytes32 minter = token.MINTER_ROLE();
        vm.prank(admin);
        token.revokeRole(minter, address(ledger));
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        vm.expectEmit(address(ledger));
        emit Finalized(id, manufacturer, 5_000, 0);
        assertEq(ledger.finalize(id), 0);
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.recMintedInEpoch(block.timestamp / EPOCH), 0, "el presupuesto no se consume");
        assertEq(_recOf(manufacturer), 0);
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
        assertEq(off.finalize(id), 0);
        assertEq(off.pointsOf(manufacturer), 5_000);
        assertEq(_recOf(manufacturer), 0);
    }

    function test_WindowComesFromAttestationVersionAndEmissionFromActiveVersion() public {
        uint256 id = _attested(5_000); // versión 2: ventana de 3 días
        _publish(0, BUDGET, 30 days, EPOCH); // versión 3: ventana de 30 días y sin emisión
        vm.warp(block.timestamp + WINDOW + 1);
        assertEq(ledger.finalize(id), 0, "la emision usa la version vigente");
        assertEq(ledger.pointsOf(manufacturer), 5_000);
        assertEq(ledger.attestationOf(id).ruleVersion, 2);
    }

    /// @dev Quien finaliza no puede dar gas justo para que la emisión falle y el productor pierda su REC:
    ///      o la llamada revierte entera, o se emite el REC completo.
    function test_FinalizeWithTightGasNeverSkipsTheMint() public {
        uint256 id = _attested(5_000);
        vm.warp(block.timestamp + WINDOW + 1);
        bool sawSuccess;
        bool sawGuard;
        for (uint256 g = 40_000; g < 400_000; g += 500) {
            uint256 snap = vm.snapshotState();
            (bool ok, bytes memory ret) =
                address(ledger).call{gas: g}(abi.encodeCall(ImpactLedger.finalize, (id)));
            if (ok) {
                sawSuccess = true;
                assertEq(_recOf(manufacturer), 5 ether, "finalizo sin emitir REC");
                assertEq(ledger.pointsOf(manufacturer), 5_000);
            } else {
                if (
                    keccak256(ret) == keccak256(abi.encodeWithSelector(ImpactLedger.InsufficientGas.selector))
                ) {
                    sawGuard = true;
                }
                assertEq(ledger.pointsOf(manufacturer), 0);
            }
            vm.revertToState(snap);
        }
        assertTrue(sawSuccess, "nunca finalizo");
        assertTrue(sawGuard, "la guarda de gas no se ejercito");
    }

    // ------------------------------------------------------------ fuzz

    /// @dev Con cualquier presupuesto, tasa y puntos, lo emitido en la época nunca supera el presupuesto y coincide
    ///      con el REC recibido; los puntos sólo aparecen al finalizar.
    function testFuzz_EpochBudgetIsNeverExceeded(uint128 budget, uint128 rate, uint256[3] memory pts) public {
        budget = uint128(bound(budget, 0, 100 ether));
        rate = uint128(bound(rate, 0, 1e21));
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
        uint256 epoch = block.timestamp / EPOCH;
        uint256 minted;
        for (uint256 i; i < 3; ++i) {
            minted += ledger.finalize(ids[i]);
            assertLe(ledger.recMintedInEpoch(epoch), budget);
        }
        assertEq(ledger.recMintedInEpoch(epoch), minted);
        assertEq(_recOf(manufacturer), minted);
        assertEq(ledger.pointsOf(manufacturer), total);
    }

    // ------------------------------------------------------------ tamaño

    function test_DeployedSizeFitsTheGasBudget() public view {
        assertLt(address(ledger).code.length, 9_500, "ImpactLedger");
        assertLt(address(rules).code.length, 9_500, "RuleBook");
    }
}
