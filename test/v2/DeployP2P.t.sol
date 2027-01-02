// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {DeployP2P} from "../../script/DeployP2P.s.sol";
import {ToKleanMerchantRegistry} from "../../src/marketplace/ToKleanMerchantRegistry.sol";
import {P2PEscrow} from "../../src/v2/P2PEscrow.sol";
import {ISellerStatus} from "../../src/v2/interfaces/ISellerStatus.sol";
import {ToKleanToken} from "../../src/token/ToKleanToken.sol";
import {P2PBase} from "./P2PEscrow.t.sol";

/// @dev Ejecuta el despliegue real del script sin transmitir nada: este contrato hace de deployer.
contract DeployP2PHarness is DeployP2P {
    function deploy(ToKleanToken token, ISellerStatus registry, address admin, address arb, address esc)
        external
        returns (P2PEscrow)
    {
        return _deploy(address(this), token, registry, admin, arb, esc);
    }
}

contract DeployP2PTest is P2PBase {
    DeployP2PHarness script;
    ISellerStatus status;

    function setUp() public override {
        super.setUp();
        script = new DeployP2PHarness();
        status = ISellerStatus(address(registry));
    }

    function test_DeploysWithSeparatedRoles() public {
        P2PEscrow e = script.deploy(token, status, admin, arbiter, escalation);
        assertEq(address(e.token()), address(token));
        assertEq(address(e.registry()), address(registry));
        assertEq(e.maxClpPerTrade(), 200_000);
        assertEq(e.maxOpenTrades(), 5);
        assertFalse(e.hasRole(e.ARBITER_ROLE(), admin) || e.hasRole(e.ESCALATION_ROLE(), admin));
        assertFalse(e.hasRole(0, address(script)));
    }

    function test_RevertWhen_UnsafeConfiguration() public {
        vm.expectRevert("DeployP2P: el deployer no conserva roles");
        script.deploy(token, status, address(script), arbiter, escalation);
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        script.deploy(token, status, admin, admin, escalation);
        vm.expectRevert("DeployP2P: token sin codigo");
        script.deploy(ToKleanToken(makeAddr("vacio")), status, admin, arbiter, escalation);
        ISellerStatus v1 = ISellerStatus(address(new ToKleanMerchantRegistry(admin)));
        vm.expectRevert("DeployP2P: no es OpenSellerRegistry");
        script.deploy(token, v1, admin, arbiter, escalation);
        vm.chainId(137);
        vm.expectRevert(abi.encodeWithSelector(P2PEscrow.MainnetNotAllowed.selector, 137));
        script.deploy(token, status, admin, arbiter, escalation);
    }
}
