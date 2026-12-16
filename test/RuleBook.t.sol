// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {RuleBook} from "../src/community/RuleBook.sol";
import {MaterialType} from "../src/common/Types.sol";

contract RuleBookTest is Test {
    address admin = makeAddr("admin");
    address stranger = makeAddr("stranger");
    bytes32 constant DOC1 = keccak256("reglas-v1-ley-rep");
    bytes32 constant DOC2 = keccak256("reglas-v2");

    RuleBook rules;

    event RulesPublished(uint256 indexed version, bytes32 docHash, string uri);

    function setUp() public {
        vm.warp(1_750_000_000);
        rules = new RuleBook(admin, DOC1, "ipfs://reglas-v1");
    }

    function _params() internal view returns (RuleBook.Params memory p) {
        p = rules.paramsOf(1);
        p.maxPointsPerKg = 5_000;
        p.epochRecBudget = 1_000 ether;
    }

    function test_MaterialTypesMatchesTheEnum() public view {
        assertEq(rules.MATERIAL_TYPES(), uint256(type(MaterialType).max) + 1);
    }

    function test_ConstructorPublishesVersionOne() public view {
        assertEq(rules.activeVersion(), 1);
        assertEq(rules.versionCount(), 1);
        (bytes32 docHash, uint64 publishedAt, RuleBook.Params memory p) = rules.getVersion(1);
        assertEq(docHash, DOC1);
        assertEq(publishedAt, block.timestamp);
        assertEq(p.maxPointsPerKg, 2_000);
        assertEq(p.epochRecBudget, 0, "la emision parte apagada");
        assertEq(p.challengeWindow, 3 days);
        assertEq(p.epochLength, 7 days);
        assertEq(p.producerCapBps, 2_500);
        for (uint256 i; i < 16; ++i) {
            assertEq(p.materialWeightBps[i], 10_000);
        }
        assertTrue(rules.hasRole(rules.GOVERNOR_ROLE(), admin));
        assertTrue(rules.hasRole(rules.DEFAULT_ADMIN_ROLE(), admin));
    }

    function test_ConstructorEmitsVersionOne() public {
        vm.expectEmit(true, true, true, true);
        emit RulesPublished(1, DOC1, "ipfs://reglas-v1");
        new RuleBook(admin, DOC1, "ipfs://reglas-v1");
    }

    function test_PublishRaisesActiveVersionAndKeepsThePast() public {
        RuleBook.Params memory p = _params();
        vm.warp(block.timestamp + 10 days);
        vm.expectEmit(address(rules));
        emit RulesPublished(2, DOC2, "ipfs://reglas-v2");
        vm.prank(admin);
        assertEq(rules.publish(DOC2, "ipfs://reglas-v2", p), 2);

        assertEq(rules.activeVersion(), 2);
        assertEq(rules.versionCount(), 2);
        (bytes32 d2, uint64 t2, RuleBook.Params memory p2) = rules.getVersion(2);
        assertEq(d2, DOC2);
        assertEq(t2, block.timestamp);
        assertEq(p2.maxPointsPerKg, 5_000);
        assertEq(p2.epochRecBudget, 1_000 ether);

        // La versión 1 queda intacta.
        (bytes32 d1, uint64 t1, RuleBook.Params memory p1) = rules.getVersion(1);
        assertEq(d1, DOC1);
        assertEq(t1, block.timestamp - 10 days);
        assertEq(p1.maxPointsPerKg, 2_000);
        assertEq(p1.epochRecBudget, 0);
    }

    function test_RevertWhen_PublishWithoutRole() public {
        RuleBook.Params memory p = _params();
        bytes32 role = rules.GOVERNOR_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, role)
        );
        vm.prank(stranger);
        rules.publish(DOC2, "", p);
        assertEq(rules.activeVersion(), 1);
    }

    function test_RevertWhen_EmptyDocHash() public {
        RuleBook.Params memory p = _params();
        vm.expectRevert(RuleBook.EmptyDocHash.selector);
        vm.prank(admin);
        rules.publish(bytes32(0), "", p);
    }

    function test_RevertWhen_InvalidParams() public {
        for (uint256 i; i < 26; ++i) {
            RuleBook.Params memory p = _params();
            if (i < 16) p.materialWeightBps[i] = 10_001;
            else if (i == 16) p.reuseBonusBps = 10_001;
            else if (i == 17) p.energyRenewableBonusBps = 10_001;
            else if (i == 18) p.energyEmissionPenaltyBpsPerKg = 10_001;
            else if (i == 19) p.circularityBonusBps = 10_001;
            else if (i == 20) p.maxPointsPerKg = 0;
            else if (i == 21) p.epochLength = 0;
            else if (i == 22) p.challengeWindow = 0;
            else if (i == 23) p.recPerPointE18 = 1 ether + 1;
            else if (i == 24) p.epochRecBudget = 1_000_000 ether + 1;
            else p.producerCapBps = 0;
            vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, i));
            vm.prank(admin);
            rules.publish(DOC2, "", p);
        }
        assertEq(rules.versionCount(), 1);
    }

    /// @dev H9: límites duros de duración de época, ventana de impugnación, tasa y presupuesto.
    function test_RevertWhen_TimeParamsOutsideHardLimits() public {
        uint64[4] memory epochs = [uint64(1), 1 days - 1, 90 days + 1, type(uint64).max];
        for (uint256 i; i < 4; ++i) {
            RuleBook.Params memory p = _params();
            p.epochLength = epochs[i];
            vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 21));
            vm.prank(admin);
            rules.publish(DOC2, "", p);
        }
        uint64[4] memory windows = [uint64(1), 1 days - 1, 30 days + 1, type(uint64).max];
        for (uint256 i; i < 4; ++i) {
            RuleBook.Params memory p = _params();
            p.challengeWindow = windows[i];
            vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 22));
            vm.prank(admin);
            rules.publish(DOC2, "", p);
        }
        RuleBook.Params memory q = _params();
        q.recPerPointE18 = type(uint128).max;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 23));
        vm.prank(admin);
        rules.publish(DOC2, "", q);
        q = _params();
        q.epochRecBudget = type(uint128).max;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 24));
        vm.prank(admin);
        rules.publish(DOC2, "", q);
        assertEq(rules.versionCount(), 1);
    }

    function test_HardLimitConstants() public view {
        assertEq(rules.MIN_EPOCH_LENGTH(), 1 days);
        assertEq(rules.MAX_EPOCH_LENGTH(), 90 days);
        assertEq(rules.MIN_CHALLENGE_WINDOW(), 1 days);
        assertEq(rules.MAX_CHALLENGE_WINDOW(), 30 days);
        assertEq(rules.MAX_EPOCH_REC_BUDGET(), 1_000_000 ether);
        assertEq(rules.MAX_REC_PER_POINT(), 1 ether);
        assertEq(rules.MAX_POINTS_PER_KG(), 100_000);
    }

    /// @dev N8 (re-auditoría): `maxPointsPerKg` tiene tope duro; N6: `producerCapBps` en [1, 10.000].
    function test_PointsPerKgAndProducerCapHardLimits() public {
        RuleBook.Params memory p = _params();
        p.maxPointsPerKg = 100_001;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 20));
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        p.maxPointsPerKg = type(uint64).max;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 20));
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        p = _params();
        p.producerCapBps = 10_001;
        vm.expectRevert(abi.encodeWithSelector(RuleBook.InvalidParam.selector, 25));
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        assertEq(rules.versionCount(), 1);

        p = _params();
        p.maxPointsPerKg = 100_000;
        p.producerCapBps = 10_000;
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        p.producerCapBps = 1;
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        assertEq(rules.paramsOf(3).maxPointsPerKg, 100_000);
        assertEq(rules.paramsOf(3).producerCapBps, 1);
    }

    function test_BoundaryParamsAreAccepted() public {
        RuleBook.Params memory p = _params();
        for (uint256 i; i < 16; ++i) {
            p.materialWeightBps[i] = 10_000;
        }
        p.reuseBonusBps = 10_000;
        p.energyRenewableBonusBps = 10_000;
        p.energyEmissionPenaltyBpsPerKg = 10_000;
        p.circularityBonusBps = 10_000;
        p.maxPointsPerKg = 1;
        p.epochLength = 1 days;
        p.challengeWindow = 1 days;
        p.recPerPointE18 = 0;
        p.epochRecBudget = 0;
        vm.prank(admin);
        rules.publish(DOC2, "", p);

        p.epochLength = 90 days;
        p.challengeWindow = 30 days;
        p.recPerPointE18 = 1 ether;
        p.epochRecBudget = 1_000_000 ether;
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        assertEq(rules.activeVersion(), 3);
    }

    function test_RevertWhen_ZeroAdmin() public {
        vm.expectRevert(RuleBook.ZeroAddress.selector);
        new RuleBook(address(0), DOC1, "ipfs://reglas-v1");
    }

    function test_RevertWhen_UnknownVersion() public {
        vm.expectRevert(abi.encodeWithSelector(RuleBook.UnknownVersion.selector, 0));
        rules.paramsOf(0);
        vm.expectRevert(abi.encodeWithSelector(RuleBook.UnknownVersion.selector, 2));
        rules.getVersion(2);
    }

    function test_GovernorRoleCanBeHandedToATimelock() public {
        address timelock = makeAddr("timelock");
        bytes32 role = rules.GOVERNOR_ROLE();
        vm.startPrank(admin);
        rules.grantRole(role, timelock);
        rules.renounceRole(role, admin);
        vm.stopPrank();

        RuleBook.Params memory p = _params();
        vm.expectRevert();
        vm.prank(admin);
        rules.publish(DOC2, "", p);
        vm.prank(timelock);
        rules.publish(DOC2, "", p);
        assertEq(rules.activeVersion(), 2);
    }

    function test_DeployedSizeFitsTheGasBudget() public view {
        assertLt(address(rules).code.length, 9_500, "RuleBook");
    }
}
