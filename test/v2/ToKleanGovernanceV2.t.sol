// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {EconomyBase} from "../EconomyBase.t.sol";
import {ToKleanGovernanceV2} from "../../src/v2/ToKleanGovernanceV2.sol";
import {ToKleanStaking} from "../../src/staking/ToKleanStaking.sol";

/// @dev Las pruebas de `ToKleanGovernance` (V1) sobre la V2. Cambian las dos que ejecutan una acción externa, que ahora
///      necesitan `approveCompliance`, y las de parámetros, que ahora tienen mínimos. Al final están los casos nuevos.
contract ToKleanGovernanceV2Test is EconomyBase {
    ToKleanGovernanceV2.Category constant CENTER = ToKleanGovernanceV2.Category.CenterAdmission;
    ToKleanGovernanceV2.Category constant PROTOCOL = ToKleanGovernanceV2.Category.ProtocolChange;
    ToKleanGovernanceV2.Category constant FUNDS = ToKleanGovernanceV2.Category.FundAllocation;
    ToKleanGovernanceV2.Category constant OTHER = ToKleanGovernanceV2.Category.Other;
    ToKleanGovernanceV2.Support constant FOR = ToKleanGovernanceV2.Support.For;
    ToKleanGovernanceV2.Support constant AGAINST = ToKleanGovernanceV2.Support.Against;
    ToKleanGovernanceV2.Support constant ABSTAIN = ToKleanGovernanceV2.Support.Abstain;

    ToKleanGovernanceV2 internal dao;

    function setUp() public override {
        super.setUp();
        dao = new ToKleanGovernanceV2(staking, admin, _params(1 days, 5 days, 2 days, 400, 100 ether));
        vm.startPrank(admin);
        staking.grantRole(staking.PARAMETERS_ROLE(), address(dao));
        dao.grantRole(dao.COMPLIANCE_ROLE(), compliance);
        dao.grantRole(dao.GUARDIAN_ROLE(), guardian);
        vm.stopPrank();
        // alice 600, bob 300, carol 100 -> total 1000 TKN en stake (quórum 4 % = 40)
        _stake(alice, 600 ether);
        _stake(bob, 300 ether);
        _stake(carol, 100 ether);
        skip(1 hours); // los stakes quedan en el pasado
    }

    function _propose(address who, ToKleanGovernanceV2.Category cat, address target, bytes memory data)
        internal
        returns (uint256)
    {
        vm.prank(who);
        return dao.propose("Titulo", "ipfs://bafydesc", keccak256("desc"), cat, target, data);
    }

    function _signal(ToKleanGovernanceV2.Category cat) internal returns (uint256) {
        return _propose(alice, cat, address(0), "");
    }

    function _toActive() internal {
        skip(1 days + 1);
    }

    function _toEnd() internal {
        skip(5 days + 1);
    }

    function _state(uint256 id) internal view returns (ToKleanGovernanceV2.State) {
        return dao.state(id);
    }

    // ----------------------------------------------------------------- crear

    function test_proposeStoresProposalAndSnapshot() public {
        uint256 t = vm.getBlockTimestamp();
        uint256 id = _signal(PROTOCOL);
        assertEq(id, 1);
        ToKleanGovernanceV2.Proposal memory p = dao.getProposal(id);
        assertEq(p.proposer, alice);
        assertEq(p.snapshot, t - 1);
        assertEq(p.voteStart, t + 1 days);
        assertEq(p.voteEnd, t + 6 days);
        assertEq(p.quorum, 40 ether);
        assertEq(p.title, "Titulo");
        assertEq(p.descriptionURI, "ipfs://bafydesc");
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Pending));
    }

    function test_proposeNeedsThresholdOnPastStake() public {
        address dave = makeAddr("dave");
        _stake(dave, 99 ether);
        skip(1);
        vm.prank(dave);
        vm.expectRevert(
            abi.encodeWithSelector(ToKleanGovernanceV2.BelowThreshold.selector, 99 ether, 100 ether)
        );
        dao.propose("T", "u", 0, OTHER, address(0), "");
    }

    function test_flashStakeInTheSameBlockCannotPropose() public {
        address dave = makeAddr("dave");
        _stake(dave, 1000 ether); // se apila en este mismo instante
        vm.prank(dave);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.BelowThreshold.selector, 0, 100 ether));
        dao.propose("T", "u", 0, OTHER, address(0), "");
    }

    function test_titleValidation() public {
        vm.startPrank(alice);
        vm.expectRevert(ToKleanGovernanceV2.InvalidTitle.selector);
        dao.propose("", "u", 0, OTHER, address(0), "");
        bytes memory long = new bytes(121);
        for (uint256 i = 0; i < long.length; i++) {
            long[i] = "a";
        }
        vm.expectRevert(ToKleanGovernanceV2.InvalidTitle.selector);
        dao.propose(string(long), "u", 0, OTHER, address(0), "");
        vm.stopPrank();
    }

    function test_unknownProposalReverts() public {
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.InvalidProposal.selector, 7));
        dao.state(7);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.InvalidProposal.selector, 0));
        dao.state(0);
    }

    // ----------------------------------------------------------------- votar

    function test_cannotVoteBeforeStartOrAfterEnd() public {
        uint256 id = _signal(PROTOCOL);
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Pending
            )
        );
        dao.castVote(id, FOR);

        _toActive();
        _toEnd();
        vm.prank(alice);
        vm.expectRevert();
        dao.castVote(id, FOR);
    }

    function test_voteWeightIsTheStakeAtSnapshot() public {
        uint256 id = _signal(PROTOCOL);
        // alice se retira y bob añade stake DESPUÉS de crearse la propuesta: no cambia sus pesos
        vm.prank(alice);
        staking.unstake(600 ether);
        _stake(bob, 500 ether);
        _toActive();

        vm.prank(alice);
        assertEq(dao.castVote(id, FOR), 600 ether);
        vm.prank(bob);
        assertEq(dao.castVote(id, AGAINST), 300 ether);
        ToKleanGovernanceV2.Proposal memory p = dao.getProposal(id);
        assertEq(p.forVotes, 600 ether);
        assertEq(p.againstVotes, 300 ether);
    }

    function test_stakeAddedAfterProposalHasNoVotingPower() public {
        uint256 id = _signal(PROTOCOL);
        address dave = makeAddr("dave");
        skip(1);
        _stake(dave, 5000 ether);
        _toActive();
        vm.prank(dave);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.NoVotingPower.selector, id, dave));
        dao.castVote(id, FOR);
    }

    function test_cannotVoteTwice() public {
        uint256 id = _signal(PROTOCOL);
        _toActive();
        vm.startPrank(alice);
        dao.castVote(id, FOR);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.AlreadyVoted.selector, id, alice));
        dao.castVote(id, AGAINST);
        vm.stopPrank();
    }

    function test_movingTknToAnotherAccountDoesNotDoubleVote() public {
        uint256 id = _signal(PROTOCOL);
        _toActive();
        vm.prank(carol);
        dao.castVote(id, FOR);
        // carol retira y pasa sus TKN a dave, que stakea: sin poder para esta propuesta
        vm.startPrank(carol);
        staking.unstake(100 ether);
        token.safeTransferFrom(carol, bob, TKN, 100 ether, "");
        vm.stopPrank();
        address dave = makeAddr("dave");
        _stake(dave, 100 ether);
        vm.prank(dave);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.NoVotingPower.selector, id, dave));
        dao.castVote(id, FOR);
    }

    // ----------------------------------------------------------------- resultados

    function test_defeatedWhenQuorumNotReached() public {
        // DAO con quórum del 50 %: 500 TKN de 1000. carol sólo aporta 100 a favor y nadie más vota.
        ToKleanGovernanceV2 strict =
            new ToKleanGovernanceV2(staking, admin, _params(1 days, 5 days, 2 days, 5000, 100 ether));
        vm.prank(alice);
        uint256 id = strict.propose("T", "u", 0, OTHER, address(0), "");
        skip(1 days + 1);
        vm.prank(carol);
        strict.castVote(id, FOR);
        skip(5 days + 1);
        assertEq(uint8(strict.state(id)), uint8(ToKleanGovernanceV2.State.Defeated));
        assertEq(strict.getProposal(id).quorum, 500 ether);

        // la misma votación sí pasa con quórum 4 %
        uint256 ok = _signal(PROTOCOL);
        skip(1 days + 1);
        vm.prank(carol);
        dao.castVote(ok, FOR);
        skip(5 days + 1);
        assertEq(uint8(_state(ok)), uint8(ToKleanGovernanceV2.State.Succeeded));
    }

    function test_defeatedWhenAgainstWinsOrTies() public {
        uint256 id = _signal(PROTOCOL);
        _toActive();
        vm.prank(alice);
        dao.castVote(id, AGAINST);
        vm.prank(bob);
        dao.castVote(id, FOR);
        _toEnd();
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Defeated));
    }

    function test_abstainCountsTowardQuorumButNotTowardsApproval() public {
        uint256 id = _signal(PROTOCOL);
        _toActive();
        vm.prank(alice);
        dao.castVote(id, ABSTAIN); // 600 abstenciones: quórum ok, pero for (0) <= against (0)
        _toEnd();
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Defeated));
    }

    function test_succeedsWithQuorumAndMajority() public {
        uint256 id = _signal(PROTOCOL);
        _toActive();
        vm.prank(carol);
        dao.castVote(id, FOR); // 100 >= quórum 40
        _toEnd();
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Succeeded));
    }

    // ----------------------------------------------------------------- ejecución

    function _approve(uint256 id) internal {
        _toActive();
        vm.prank(alice);
        dao.castVote(id, FOR);
        _toEnd();
    }

    function test_fullLifecycleExecutesTheCallThroughTheDao() public {
        bytes memory data = abi.encodeCall(ToKleanStaking.setAprBps, (2000));
        uint256 id = _propose(alice, PROTOCOL, address(staking), data);
        _approve(id);

        dao.queue(id);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Queued));
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.TimelockNotElapsed.selector, id, dao.getProposal(id).eta
            )
        );
        dao.execute(id);

        skip(2 days);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.ComplianceRequired.selector, id));
        dao.execute(id);
        vm.prank(compliance);
        dao.approveCompliance(id);
        dao.execute(id);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Executed));
        assertEq(staking.aprBps(), 2000);

        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Executed
            )
        );
        dao.execute(id);
    }

    function test_signalProposalExecutesWithoutACall() public {
        uint256 id = _signal(OTHER);
        _approve(id);
        dao.queue(id);
        skip(2 days);
        dao.execute(id);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Executed));
    }

    function test_cannotQueueOrExecuteOutOfOrder() public {
        uint256 id = _signal(OTHER);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Pending
            )
        );
        dao.queue(id);
        _approve(id);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Succeeded
            )
        );
        dao.execute(id);
        dao.queue(id);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Queued
            )
        );
        dao.queue(id);
    }

    function test_queuedProposalExpiresAfterGracePeriod() public {
        uint256 id = _signal(OTHER);
        _approve(id);
        dao.queue(id);
        skip(2 days + 14 days + 1);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Expired));
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Expired
            )
        );
        dao.execute(id);
    }

    function test_failingTargetCallRevertsAndKeepsTheProposalQueued() public {
        // setAprBps(6000) supera el máximo del staking
        bytes memory data = abi.encodeCall(ToKleanStaking.setAprBps, (6000));
        uint256 id = _propose(alice, PROTOCOL, address(staking), data);
        _approve(id);
        dao.queue(id);
        skip(2 days);
        vm.prank(compliance);
        dao.approveCompliance(id);
        vm.expectRevert(abi.encodeWithSelector(ToKleanStaking.AprTooHigh.selector, uint16(6000)));
        dao.execute(id);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Queued));
    }

    // ----------------------------------------------------------------- compliance

    function test_fundAndCenterProposalsNeedComplianceApproval() public {
        assertTrue(dao.requiresCompliance(FUNDS));
        assertTrue(dao.requiresCompliance(CENTER));
        assertFalse(dao.requiresCompliance(PROTOCOL));
        assertFalse(dao.requiresCompliance(OTHER));

        uint256 id = _signal(FUNDS);
        _approve(id);
        dao.queue(id);
        skip(2 days);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.ComplianceRequired.selector, id));
        dao.execute(id);

        vm.prank(compliance);
        dao.approveCompliance(id);
        dao.execute(id);
        assertEq(uint8(_state(id)), uint8(ToKleanGovernanceV2.State.Executed));
    }

    function test_complianceCanApproveOnceTheVoteSucceeded() public {
        uint256 id = _signal(CENTER);
        vm.prank(compliance);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Pending
            )
        );
        dao.approveCompliance(id);

        _approve(id);
        vm.prank(compliance);
        dao.approveCompliance(id); // en Succeeded
    }

    function test_onlyComplianceRoleCanApprove() public {
        uint256 id = _signal(FUNDS);
        _approve(id);
        bytes32 role = dao.COMPLIANCE_ROLE();
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, alice, role)
        );
        dao.approveCompliance(id);
    }

    // ----------------------------------------------------------------- cancelar

    function test_proposerOrGuardianCanCancelOthersCannot() public {
        uint256 a = _signal(OTHER);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.NotProposerOrGuardian.selector, bob));
        dao.cancel(a);

        vm.prank(alice);
        dao.cancel(a);
        assertEq(uint8(_state(a)), uint8(ToKleanGovernanceV2.State.Canceled));

        uint256 b = _signal(OTHER);
        vm.prank(guardian);
        dao.cancel(b);
        assertEq(uint8(_state(b)), uint8(ToKleanGovernanceV2.State.Canceled));

        _toActive();
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, b, ToKleanGovernanceV2.State.Canceled
            )
        );
        dao.cancel(b);
    }

    function test_cannotCancelAnExecutedProposal() public {
        uint256 id = _signal(OTHER);
        _approve(id);
        dao.queue(id);
        skip(2 days);
        dao.execute(id);
        vm.prank(guardian);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.WrongState.selector, id, ToKleanGovernanceV2.State.Executed
            )
        );
        dao.cancel(id);
    }

    // ----------------------------------------------------------------- guardián

    function test_guardianPauseBlocksGovernanceFor72hAndThenExpires() public {
        uint256 id = _signal(OTHER);
        _toActive();
        vm.prank(guardian);
        dao.emergencyPause();
        uint48 until = dao.pausedUntil();
        assertEq(until, vm.getBlockTimestamp() + 72 hours);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.PausedByGuardian.selector, until));
        dao.castVote(id, FOR);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.PausedByGuardian.selector, until));
        dao.propose("T", "u", 0, OTHER, address(0), "");

        skip(72 hours);
        vm.prank(alice);
        dao.castVote(id, FOR); // la pausa expira sola
    }

    function test_pauseBlocksQueueAndExecute() public {
        uint256 id = _signal(OTHER);
        _approve(id);
        vm.prank(guardian);
        dao.emergencyPause();
        vm.expectRevert(
            abi.encodeWithSelector(ToKleanGovernanceV2.PausedByGuardian.selector, dao.pausedUntil())
        );
        dao.queue(id);
    }

    function test_guardianCannotRepauseDuringCooldown() public {
        vm.prank(guardian);
        dao.emergencyPause();
        skip(72 hours);
        vm.prank(guardian);
        vm.expectRevert(
            abi.encodeWithSelector(
                ToKleanGovernanceV2.PauseCooldown.selector, uint48(vm.getBlockTimestamp() + 7 days)
            )
        );
        dao.emergencyPause();
        skip(7 days);
        vm.prank(guardian);
        dao.emergencyPause();
    }

    function test_onlyGuardianCanPause() public {
        bytes32 role = dao.GUARDIAN_ROLE();
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, alice, role)
        );
        dao.emergencyPause();
    }

    function test_cancelStillWorksDuringPause() public {
        uint256 id = _signal(OTHER);
        vm.startPrank(guardian);
        dao.emergencyPause();
        dao.cancel(id);
        vm.stopPrank();
    }

    // ----------------------------------------------------------------- parámetros

    function _params(uint48 delay, uint48 period, uint48 timelock, uint16 quorum, uint256 threshold)
        internal
        pure
        returns (ToKleanGovernanceV2.Params memory)
    {
        return ToKleanGovernanceV2.Params(delay, period, timelock, quorum, threshold);
    }

    function test_paramsCannotBeChangedDirectly() public {
        vm.prank(admin);
        vm.expectRevert(ToKleanGovernanceV2.NotGovernance.selector);
        dao.setParams(_params(0, 1 days, 0, 100, 1 ether));
    }

    function test_daoCanChangeItsOwnParameters() public {
        bytes memory data =
            abi.encodeCall(ToKleanGovernanceV2.setParams, (_params(1 hours, 2 days, 1 days, 1000, 50 ether)));
        uint256 id = _propose(alice, PROTOCOL, address(dao), data);
        _approve(id);
        dao.queue(id);
        skip(2 days);
        dao.execute(id);

        (uint48 delay, uint48 period, uint48 timelock, uint16 quorum, uint256 threshold) = dao.params();
        assertEq(delay, 1 hours);
        assertEq(period, 2 days);
        assertEq(timelock, 1 days);
        assertEq(quorum, 1000);
        assertEq(threshold, 50 ether);
    }

    function test_invalidParamsAreRejected() public {
        ToKleanGovernanceV2.Params[9] memory bad = [
            _params(1 hours - 1, 1 days, 1 days, 100, 1 ether), // retraso bajo el mínimo
            _params(14 days + 1, 1 days, 1 days, 100, 1 ether),
            _params(1 hours, 1 days - 1, 1 days, 100, 1 ether), // período bajo el mínimo
            _params(1 hours, 30 days + 1, 1 days, 100, 1 ether),
            _params(1 hours, 1 days, 1 days - 1, 100, 1 ether), // timelock bajo el mínimo
            _params(1 hours, 1 days, 30 days + 1, 100, 1 ether),
            _params(1 hours, 1 days, 1 days, 99, 1 ether), // quórum bajo el mínimo
            _params(1 hours, 1 days, 1 days, 10_001, 1 ether),
            _params(1 hours, 1 days, 1 days, 100, 1 ether - 1) // umbral bajo el mínimo
        ];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(ToKleanGovernanceV2.InvalidParams.selector);
            new ToKleanGovernanceV2(staking, admin, bad[i]);
        }
    }

    function test_minimumParamsAreAccepted() public {
        new ToKleanGovernanceV2(staking, admin, _params(1 hours, 1 days, 1 days, 100, 1 ether));
    }

    function test_constructorRejectsZeroAddresses() public {
        vm.expectRevert(ToKleanGovernanceV2.ZeroAddress.selector);
        new ToKleanGovernanceV2(staking, address(0), _params(0, 1 days, 0, 400, 1 ether));
    }

    // ----------------------------------------------------------------- V2: la acción manda, no la categoría

    function testFuzz_ExternalActionNeedsComplianceInEveryCategory(uint8 cat) public {
        ToKleanGovernanceV2.Category category = ToKleanGovernanceV2.Category(cat % 4);
        uint256 id =
            _propose(alice, category, address(staking), abi.encodeCall(ToKleanStaking.setAprBps, (2000)));
        assertTrue(dao.proposalRequiresCompliance(id));
        _approve(id);
        dao.queue(id);
        skip(2 days);
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.ComplianceRequired.selector, id));
        dao.execute(id);
        assertEq(staking.aprBps(), APR);

        vm.prank(compliance);
        dao.approveCompliance(id);
        dao.execute(id);
        assertEq(staking.aprBps(), 2000);
    }

    function test_ProposalRequiresComplianceView() public {
        bytes memory data =
            abi.encodeCall(ToKleanGovernanceV2.setParams, (_params(1 hours, 2 days, 1 days, 1000, 50 ether)));
        assertFalse(dao.proposalRequiresCompliance(_signal(OTHER)), "senal");
        assertFalse(dao.proposalRequiresCompliance(_signal(PROTOCOL)), "senal de protocolo");
        assertFalse(
            dao.proposalRequiresCompliance(_propose(alice, PROTOCOL, address(dao), data)), "propia DAO"
        );
        assertTrue(dao.proposalRequiresCompliance(_signal(FUNDS)), "fondos");
        assertTrue(dao.proposalRequiresCompliance(_signal(CENTER)), "centro");
        assertTrue(
            dao.proposalRequiresCompliance(_propose(alice, FUNDS, address(dao), data)), "fondos propia DAO"
        );
        vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.InvalidProposal.selector, 99));
        dao.proposalRequiresCompliance(99);
    }

    /// @dev De las llamadas a la propia DAO, sólo `setParams` queda exenta, y aprobarse a sí misma no es posible.
    function test_SelfCallsOtherThanSetParamsNeedCompliance() public {
        // Aunque la DAO fuera administradora de sí misma
        vm.prank(admin);
        dao.grantRole(bytes32(0), address(dao));
        bytes32 role = dao.COMPLIANCE_ROLE();
        bytes[5] memory calls = [
            abi.encodeCall(dao.grantRole, (role, alice)),
            abi.encodeCall(dao.revokeRole, (role, compliance)),
            abi.encodeCall(dao.approveCompliance, (1)),
            abi.encodeCall(dao.execute, (1)),
            bytes("")
        ];
        _toActive();
        for (uint256 i; i < calls.length; ++i) {
            uint256 id = _propose(alice, OTHER, address(dao), calls[i]);
            assertTrue(dao.proposalRequiresCompliance(id));
            _approve(id);
            dao.queue(id);
            skip(2 days);
            vm.expectRevert(abi.encodeWithSelector(ToKleanGovernanceV2.ComplianceRequired.selector, id));
            dao.execute(id);
        }
        assertFalse(dao.hasRole(role, alice));
        assertTrue(dao.hasRole(role, compliance));
    }

    /// @dev El selector de `setParams` sólo exime si el destino es la propia DAO.
    function test_SetParamsSelectorOnAnotherContractNeedsCompliance() public {
        bytes memory data =
            abi.encodeCall(ToKleanGovernanceV2.setParams, (_params(1 hours, 2 days, 1 days, 1000, 50 ether)));
        assertTrue(dao.proposalRequiresCompliance(_propose(alice, OTHER, address(staking), data)));
    }
}
