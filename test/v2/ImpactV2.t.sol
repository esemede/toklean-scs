// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ImpactV2Base} from "./BaseV2.t.sol";
import {TreeNFT} from "../../src/TreeNFT.sol";
import {RecyclingBatchNFT} from "../../src/RecyclingBatchNFT.sol";
import {CleanupActionNFT} from "../../src/CleanupActionNFT.sol";
import {MaterialType} from "../../src/common/Types.sol";
import {ToKleanMerchantRegistry} from "../../src/marketplace/ToKleanMerchantRegistry.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {ToKleanStaking} from "../../src/staking/ToKleanStaking.sol";
import {ToKleanToken} from "../../src/token/ToKleanToken.sol";
import {ToKleanGovernanceV2} from "../../src/v2/ToKleanGovernanceV2.sol";
import {ImpactNFTBaseV2} from "../../src/v2/ImpactNFTBaseV2.sol";
import {UniqueEvidence} from "../../src/v2/UniqueEvidence.sol";
import {TreeNFTV2} from "../../src/v2/TreeNFTV2.sol";
import {IRecyclingBatchV2} from "../../src/v2/interfaces/IRecyclingBatchV2.sol";
import {CleanupActionNFTV2} from "../../src/v2/CleanupActionNFTV2.sol";
import {TreeLib} from "../../src/v2/lib/TreeLib.sol";
import {BatchLib} from "../../src/v2/lib/BatchLib.sol";
import {IMetadataRenderer} from "../../src/v2/metadata/IMetadataRenderer.sol";

/// @dev Evidencia de registro única, igualdad de metadata con la V1 y presupuesto de gas de despliegue.
contract ImpactV2Test is ImpactV2Base {
    bytes32 constant EV2 = keccak256("evidence-2");

    function setUp() public override {
        super.setUp();
        _deployImpactV2();
    }

    function _plant(TreeNFT t, address who, bytes32 ev) internal returns (uint256) {
        vm.prank(who);
        return t.plant("Quillay \"rojo\"", -34_585_000, -70_989_000, 0, ev, URI);
    }

    function _register(RecyclingBatchNFT b, bytes32 ev) internal returns (uint256) {
        vm.prank(collector);
        return b.registerCollection(MaterialType.Glass, 10_000, "San Fernando", ev, URI);
    }

    function _campaign(CleanupActionNFT c) internal returns (uint256) {
        vm.prank(organizer);
        return
            c.createCampaign("Limpieza", "Playa", 0, 0, uint64(block.timestamp), uint64(block.timestamp + 1));
    }

    function _used(bytes32 ev, uint256 id) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(UniqueEvidence.EvidenceAlreadyUsed.selector, ev, id);
    }

    // ------------------------------------------------------------------ árboles

    function _verify(uint256 id, bool approved) internal {
        vm.prank(verifier);
        treesV2.verifyPlanting(id, approved, 20, keccak256("visita"), URI);
    }

    function test_TreeEvidenceIsReservedOnApproval() public {
        TreeNFT t = TreeNFT(address(treesV2));
        uint256 id = _plant(t, alice, EV);
        assertEq(treesV2.evidenceUsedBy(EV), 0);
        _verify(id, true);
        assertEq(treesV2.evidenceUsedBy(EV), id);
        vm.prank(bob);
        vm.expectRevert(_used(EV, id));
        t.plant("Peumo", 0, 0, 0, EV, URI);
    }

    /// @dev Un registro pendiente de otra cuenta con el mismo hash no impide plantar ni ser aprobado.
    function test_PendingTreeDoesNotBlockAnotherAccount() public {
        TreeNFT t = TreeNFT(address(treesV2));
        uint256 first = _plant(t, bob, EV);
        uint256 second = _plant(t, alice, EV);
        _verify(second, true);
        assertEq(treesV2.evidenceUsedBy(EV), second);

        // la misma evidencia no acredita dos árboles; el otro sólo se puede rechazar
        vm.prank(verifier);
        vm.expectRevert(_used(EV, second));
        treesV2.verifyPlanting(first, true, 20, EV2, URI);
        _verify(first, false);
        assertEq(treesV2.evidenceUsedBy(EV), second);
        assertEq(treesV2.totalVerifiedTrees(), 1);
    }

    function test_RejectedTreeCanBePlantedAgainWithTheSameEvidence() public {
        TreeNFT t = TreeNFT(address(treesV2));
        _verify(_plant(t, alice, EV), false);
        uint256 again = _plant(t, alice, EV);
        _verify(again, true);
        assertEq(treesV2.evidenceUsedBy(EV), again);
    }

    // ------------------------------------------------------------------ lotes

    function test_RevertWhen_BatchEvidenceReusedEvenIfRejected() public {
        RecyclingBatchNFT b = RecyclingBatchNFT(address(batchesV2));
        uint256 id = _register(b, EV);
        vm.prank(collector);
        vm.expectRevert(_used(EV, id));
        b.registerCollection(MaterialType.PET, 1, "Otro", EV, URI);
        vm.prank(verifier);
        b.reject(id, EV2, URI);
        vm.prank(collector);
        vm.expectRevert(_used(EV, id));
        b.registerCollection(MaterialType.PET, 1, "Otro", EV, URI);
        assertEq(b.totalMinted(), 1);
    }

    function _secondVerifier() internal returns (address who) {
        who = makeAddr("verifier2");
        bytes32 role = batchesV2.VERIFIER_ROLE();
        vm.prank(admin);
        batchesV2.grantRole(role, who);
    }

    function _expectNotIndependent(uint256 id, address who) internal {
        vm.prank(who);
        vm.expectRevert(abi.encodeWithSelector(ImpactNFTBaseV2.SelfVerification.selector, id, who));
        batchesV2.releaseEvidence(id);
    }

    function test_SecondVerifierReleasesEvidenceOfRejectedBatch() public {
        RecyclingBatchNFT b = RecyclingBatchNFT(address(batchesV2));
        address second = _secondVerifier();
        uint256 id = _register(b, EV);
        vm.prank(second);
        vm.expectRevert(
            abi.encodeWithSelector(
                IRecyclingBatchV2.InvalidStage.selector, id, IRecyclingBatchV2.Stage.Collected
            )
        );
        batchesV2.releaseEvidence(id);

        // un despacho sin aceptar no cambia nada: sigue sin llegar al centro
        vm.prank(collector);
        b.dispatch(id, center);
        vm.prank(verifier);
        b.reject(id, EV2, URI);
        _expectNotIndependent(id, verifier); // quien lo rechazó

        vm.prank(second);
        vm.expectEmit(address(batchesV2));
        emit IRecyclingBatchV2.EvidenceReleased(id, EV, second);
        batchesV2.releaseEvidence(id);
        assertEq(batchesV2.evidenceUsedBy(EV), 0);

        // liberar otra vez el primero no afecta al lote que la usa después
        uint256 next = _register(b, EV);
        vm.prank(second);
        vm.expectRevert(abi.encodeWithSelector(IRecyclingBatchV2.EvidenceNotHeld.selector, id));
        batchesV2.releaseEvidence(id);
        assertEq(batchesV2.evidenceUsedBy(EV), next);
    }

    function test_RevertWhen_ReleaseIsNotIndependent() public {
        uint256 id = _register(RecyclingBatchNFT(address(batchesV2)), EV);
        bytes32 role = batchesV2.VERIFIER_ROLE();
        vm.prank(verifier);
        batchesV2.reject(id, EV2, URI);
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", bob, role)
        );
        batchesV2.releaseEvidence(id);
        vm.prank(admin);
        batchesV2.grantRole(role, collector);
        _expectNotIndependent(id, collector);
    }

    /// @dev Un lote ya pesado en el centro acreditó gramos: su evidencia no se libera en ninguna etapa posterior.
    function test_EvidenceOfWeighedBatchIsNeverReleased() public {
        address second = _secondVerifier();
        for (uint256 stage; stage < 5; ++stage) {
            bytes32 ev = bytes32(stage + 1);
            uint256 id = _register(RecyclingBatchNFT(address(batchesV2)), ev);
            _advanceTo(id, stage);
            vm.prank(verifier);
            batchesV2.reject(id, EV2, URI);
            vm.prank(second);
            vm.expectRevert(abi.encodeWithSelector(IRecyclingBatchV2.EvidenceAlreadyCredited.selector, id));
            batchesV2.releaseEvidence(id);
            vm.prank(collector);
            vm.expectRevert(_used(ev, id));
            batchesV2.registerCollection(MaterialType.PET, 10_000, "x", ev, URI);
        }
        assertEq(batchesV2.verifiedGramsByCollector(collector), 5 * 10_000);
    }

    /// @dev 0 centro, 1 clasificado, 2 recicladora, 3 procesado, 4 fabricante.
    function _advanceTo(uint256 id, uint256 stage) internal {
        _handOff(id, collector, center);
        if (stage == 0) return;
        vm.prank(center);
        batchesV2.recordSorting(id, 10_000, EV, URI);
        if (stage == 1) return;
        _handOff(id, center, recycler);
        if (stage == 2) return;
        vm.prank(recycler);
        batchesV2.recordProcessing(id, 10_000, EV, URI);
        if (stage == 3) return;
        _handOff(id, recycler, manufacturer);
    }

    function _handOff(uint256 id, address from, address to) internal {
        vm.prank(from);
        batchesV2.dispatch(id, to);
        vm.prank(to);
        batchesV2.acceptBatch(id, 10_000, EV, URI);
    }

    /// @dev Aceptar exige lo mismo que despachar, con los roles vigentes en ese momento.
    function test_HazardousAuthorizationIsCheckedOnAccept() public {
        bytes32 h = batchesV2.HAZARDOUS_HANDLER_ROLE();
        vm.startPrank(admin);
        batchesV2.grantRole(h, center);
        batchesV2.grantRole(h, recycler);
        vm.stopPrank();
        vm.prank(collector);
        uint256 id = batchesV2.registerCollection(MaterialType.Batteries, 10_000, "x", EV, URI);
        _acceptNeedsHazardousRole(id, collector, center, h);
        vm.prank(center);
        batchesV2.recordSorting(id, 10_000, EV, URI);
        _acceptNeedsHazardousRole(id, center, recycler, h);
        vm.prank(recycler);
        batchesV2.recordProcessing(id, 10_000, EV, URI);
        // procesado ya no es peligroso: el fabricante no necesita la autorización
        _handOff(id, recycler, manufacturer);
        assertEq(batchesV2.ownerOf(id), manufacturer);
    }

    function _acceptNeedsHazardousRole(uint256 id, address from, address to, bytes32 h) internal {
        vm.prank(from);
        batchesV2.dispatch(id, to);
        vm.prank(admin);
        batchesV2.revokeRole(h, to);
        vm.prank(to);
        vm.expectRevert(abi.encodeWithSelector(IRecyclingBatchV2.MissingRole.selector, to, h));
        batchesV2.acceptBatch(id, 10_000, EV, URI);
        assertEq(batchesV2.ownerOf(id), from);
        vm.prank(admin);
        batchesV2.grantRole(h, to);
        vm.prank(to);
        batchesV2.acceptBatch(id, 10_000, EV, URI);
    }

    function test_LaterStepsMayShareEvidence() public {
        RecyclingBatchNFT b = RecyclingBatchNFT(address(batchesV2));
        uint256[2] memory ids = [_register(b, EV), _register(b, EV2)];
        for (uint256 i; i < 2; ++i) {
            vm.prank(collector);
            b.dispatch(ids[i], center);
            vm.prank(center);
            b.acceptBatch(ids[i], 10_000, keccak256("guia"), URI);
            assertEq(b.ownerOf(ids[i]), center);
        }
        assertEq(batchesV2.evidenceUsedBy(keccak256("guia")), 0);
    }

    /// @dev El custodio no puede mover el lote por ninguna vía de ERC-721; tampoco un tercero aprobado.
    function test_BatchCannotMoveOutsideHandoff() public {
        uint256 id = _register(RecyclingBatchNFT(address(batchesV2)), EV);
        bytes4 err = IRecyclingBatchV2.TransferOnlyViaHandoff.selector;
        vm.startPrank(collector);
        vm.expectRevert(err);
        batchesV2.transferFrom(collector, bob, id);
        vm.expectRevert(err);
        batchesV2.safeTransferFrom(collector, bob, id);
        vm.expectRevert(err);
        batchesV2.safeTransferFrom(collector, bob, id, "");
        vm.expectRevert(err);
        batchesV2.approve(bob, id);
        vm.expectRevert(err);
        batchesV2.setApprovalForAll(bob, true);
        vm.stopPrank();
        assertEq(batchesV2.ownerOf(id), collector);
    }

    function test_PauseBlocksEveryBatchStep() public {
        uint256 id = _register(RecyclingBatchNFT(address(batchesV2)), EV);
        vm.prank(collector);
        batchesV2.dispatch(id, center);
        vm.prank(admin);
        batchesV2.pause();
        bytes4 paused = bytes4(keccak256("EnforcedPause()"));
        vm.prank(center);
        vm.expectRevert(paused);
        batchesV2.acceptBatch(id, 10_000, EV, URI);
        vm.prank(verifier);
        vm.expectRevert(paused);
        batchesV2.reject(id, EV, URI);
        vm.prank(collector);
        vm.expectRevert(paused);
        batchesV2.registerCollection(MaterialType.PET, 1, "x", EV2, URI);
    }

    function test_RejectedBatchCannotBeRejectedAgainNorEmptyEvidence() public {
        uint256 id = _register(RecyclingBatchNFT(address(batchesV2)), EV);
        vm.startPrank(verifier);
        vm.expectRevert(ImpactNFTBaseV2.EmptyEvidence.selector);
        batchesV2.reject(id, 0, URI);
        batchesV2.reject(id, EV2, URI);
        vm.expectRevert(
            abi.encodeWithSelector(
                IRecyclingBatchV2.InvalidStage.selector, id, IRecyclingBatchV2.Stage.Rejected
            )
        );
        batchesV2.reject(id, EV2, URI);
        vm.stopPrank();
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(IRecyclingBatchV2.MissingRole.selector, bob, keccak256("VERIFIER_ROLE"))
        );
        batchesV2.reject(id, EV2, URI);
    }

    // ------------------------------------------------------------------ limpiezas

    function test_RevertWhen_CampaignEvidenceReused() public {
        CleanupActionNFT c = CleanupActionNFT(address(cleanupsV2));
        uint256 a = _campaign(c);
        uint256 b = _campaign(c);
        skip(1);
        vm.startPrank(verifier);
        c.finalizeCampaign(a, EV2, 1, EV, URI);
        vm.expectRevert(_used(EV, a));
        c.finalizeCampaign(b, EV2, 1, EV, URI);
        c.finalizeCampaign(b, EV2, 1, EV2, URI);
        vm.stopPrank();
    }

    function test_BadgeCannotMoveByAnyPath() public {
        (uint256 id,) = _badge(CleanupActionNFT(address(cleanupsV2)));
        vm.startPrank(alice);
        cleanupsV2.approve(bob, id);
        vm.expectRevert(CleanupActionNFTV2.Soulbound.selector);
        cleanupsV2.safeTransferFrom(alice, bob, id);
        vm.stopPrank();
        vm.startPrank(bob);
        vm.expectRevert(CleanupActionNFTV2.Soulbound.selector);
        cleanupsV2.transferFrom(alice, bob, id);
        vm.expectRevert(CleanupActionNFTV2.Soulbound.selector);
        cleanupsV2.safeTransferFrom(alice, bob, id, "");
        vm.stopPrank();
    }

    /// @dev Cada contrato lleva su propio registro: la misma foto puede acreditar un árbol y una jornada.
    function test_EvidenceIsUniquePerContractOnly() public {
        _plant(TreeNFT(address(treesV2)), alice, EV);
        _register(RecyclingBatchNFT(address(batchesV2)), EV);
    }

    // ------------------------------------------------------------------ metadata idéntica a la V1

    function _badge(CleanupActionNFT c) internal returns (uint256 id, uint256 campaignId) {
        campaignId = _campaign(c);
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(alice, campaignId, uint96(1_500)))));
        skip(1);
        vm.prank(verifier);
        c.finalizeCampaign(campaignId, leaf, 2_000, EV, URI);
        id = c.claim(alice, campaignId, 1_500, new bytes32[](0));
    }

    function test_TreeTokenURIMatchesV1() public {
        TreeNFT[2] memory t = [trees, TreeNFT(address(treesV2))];
        string[3] memory v1;
        for (uint256 i; i < 2; ++i) {
            vm.warp(1_750_000_000);
            string[3] memory out;
            uint256 id = _plant(t[i], alice, EV);
            out[0] = t[i].tokenURI(id);
            vm.prank(verifier);
            t[i].verifyPlanting(id, true, 22, EV, URI);
            skip(400 days);
            vm.prank(verifier);
            t[i].recordCheckpoint(id, 180, 90, TreeNFT.TreeStatus.Growing, EV, URI);
            out[1] = t[i].tokenURI(id);
            uint256 other = _plant(t[i], bob, EV2);
            vm.prank(verifier);
            t[i].verifyPlanting(other, false, 0, EV, URI);
            out[2] = t[i].tokenURI(other);
            if (i == 0) {
                v1 = out;
            } else {
                for (uint256 k; k < 3; ++k) {
                    assertEq(out[k], v1[k]);
                }
            }
        }
    }

    function test_BatchTokenURIMatchesV1() public {
        RecyclingBatchNFT[2] memory b = [batches, RecyclingBatchNFT(address(batchesV2))];
        vm.startPrank(admin);
        batches.grantRole(batches.HAZARDOUS_HANDLER_ROLE(), center);
        batchesV2.grantRole(batchesV2.HAZARDOUS_HANDLER_ROLE(), center);
        vm.stopPrank();
        for (uint256 m; m < 16; ++m) {
            string[2] memory out;
            for (uint256 i; i < 2; ++i) {
                vm.prank(collector);
                uint256 id =
                    b[i].registerCollection(MaterialType(m), 1_000, "Ruta \"5\"", bytes32(m + 1), URI);
                vm.prank(collector);
                b[i].dispatch(id, center);
                vm.prank(center);
                b[i].acceptBatch(id, 990, EV, URI);
                out[i] = b[i].tokenURI(id);
            }
            assertEq(out[1], out[0]);
        }
    }

    function test_CleanupTokenURIMatchesV1() public {
        (uint256 a,) = _badge(cleanups);
        vm.warp(1_750_000_000);
        (uint256 b,) = _badge(CleanupActionNFT(address(cleanupsV2)));
        assertEq(cleanupsV2.tokenURI(b), cleanups.tokenURI(a));
    }

    function test_TokenURIOfUnknownTokenReverts() public {
        vm.expectRevert(abi.encodeWithSignature("ERC721NonexistentToken(uint256)", 9));
        treesV2.tokenURI(9);
    }

    function test_RevertWhen_RendererHasNoCode() public {
        vm.expectRevert(ImpactNFTBaseV2.ZeroAddress.selector);
        new TreeNFTV2(admin, "", IMetadataRenderer(address(0)));
        vm.expectRevert(ImpactNFTBaseV2.ZeroAddress.selector);
        new TreeNFTV2(admin, "", IMetadataRenderer(address(0xBEEF)));
    }

    // ------------------------------------------------------------------ presupuesto de gas de despliegue

    /// @dev Foundry no simula el precio por byte de Sepolia. Con `eth_estimateGas` del initcode real (2027-01-01,
    ///      bloque 12456236) se midieron entre 1.597 y 1.658 de gas por byte de runtime; aquí se usa 1.660. Antes de
    ///      desplegar hay que volver a medir.
    function test_DeploymentFitsSepoliaTransactionGasCap() public {
        ToKleanCatalogV2 cat = new ToKleanCatalogV2(products, new ToKleanMerchantRegistry(admin), admin);
        _fits(address(treesV2), "TreeNFTV2");
        _fits(address(batchesV2), "RecyclingBatchNFTV2");
        _fits(address(cleanupsV2), "CleanupActionNFTV2");
        _fits(address(treesV2.renderer()), "TreeMetadata");
        _fits(address(batchesV2.renderer()), "BatchMetadata");
        _fits(address(cleanupsV2.renderer()), "CleanupMetadata");
        _fits(address(TreeLib), "TreeLib");
        _fits(address(BatchLib), "BatchLib");
        _fits(address(cat), "ToKleanCatalogV2");
        ToKleanStaking staking = new ToKleanStaking(new ToKleanToken(admin, 1 ether), admin, 1250);
        ToKleanGovernanceV2.Params memory p = ToKleanGovernanceV2.Params(1 days, 5 days, 2 days, 400, 1 ether);
        _fits(address(new ToKleanGovernanceV2(staking, admin, p)), "ToKleanGovernanceV2");
    }

    function _fits(address c, string memory label) private view {
        assertGt(c.code.length, 0, label);
        assertLt(c.code.length * 1_660, 16_777_216, label);
    }
}
