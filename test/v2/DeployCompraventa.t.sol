// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {DeployCompraventa} from "../../script/DeployCompraventa.s.sol";
import {ToKleanToken} from "../../src/token/ToKleanToken.sol";
import {CircularProductNFT} from "../../src/CircularProductNFT.sol";
import {LivingProduct, IProductPassport} from "../../src/marketplace/LivingProduct.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {MarketplaceBase} from "../MarketplaceBase.t.sol";

/// @dev Ejecuta el despliegue real del script sin transmitir nada: este contrato hace de deployer.
contract DeployHarness is DeployCompraventa {
    function deploy(Cfg memory c, ToKleanToken token, CircularProductNFT products, address living)
        external
        returns (Deployed memory)
    {
        return _deploy(c, address(this), token, products, living);
    }
}

contract DeployCompraventaTest is MarketplaceBase {
    DeployHarness script;
    LivingProduct living;

    function setUp() public override {
        super.setUp();
        script = new DeployHarness();
        living = new LivingProduct(IProductPassport(address(products)));
    }

    function _cfg() internal view returns (DeployCompraventa.Cfg memory) {
        return DeployCompraventa.Cfg(admin, merchantAdmin, arbiter, treasury, FEE, POR_BPS);
    }

    function _run() internal returns (DeployCompraventa.Deployed memory) {
        return script.deploy(_cfg(), token, products, address(living));
    }

    function test_WiringAndOnlyTkln() public {
        DeployCompraventa.Deployed memory d = _run();
        assertEq(address(d.catalog.registry()), address(d.registry));
        assertEq(address(d.market.registry()), address(d.registry));
        assertEq(address(d.market.catalog()), address(d.catalog));
        assertEq(d.catalog.marketplace(), address(d.market));
        assertEq(d.catalog.living(), address(living));
        assertEq(address(d.nft.impact()), address(d.impact));
        assertEq(address(d.impact.nft()), address(d.nft));
        assertEq(address(d.impact.registry()), address(d.registry));
        assertEq(d.market.treasury(), treasury);
        assertEq(d.market.feeBps(), FEE);
        assertTrue(d.catalog.acceptedPayment(1));
        assertFalse(d.catalog.acceptedPayment(2));
        assertFalse(d.catalog.acceptedPayment(3));

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.PaymentNotAccepted.selector, 2));
        d.catalog.createListing(ToKleanCatalogV2.Kind.Product, 2, 1 ether, 1, META, false, 0, false);
    }

    function test_FinalRoles() public {
        DeployCompraventa.Deployed memory d = _run();
        bytes32 moderator = d.registry.MERCHANT_ADMIN_ROLE();
        bytes32 arb = d.market.ARBITER_ROLE();
        bytes32 params = d.market.PARAMETERS_ROLE();
        bytes32 pauser = d.catalog.PAUSER_ROLE();

        assertTrue(d.registry.hasRole(0, admin) && d.registry.hasRole(moderator, merchantAdmin));
        assertTrue(d.registry.hasRole(d.registry.MARKETPLACE_ROLE(), address(d.market)));
        assertTrue(d.catalog.hasRole(0, admin) && d.catalog.hasRole(pauser, admin));
        assertTrue(d.catalog.hasRole(params, admin));
        assertTrue(d.market.hasRole(0, admin) && d.market.hasRole(params, admin));
        assertTrue(d.market.hasRole(arb, arbiter));
        assertTrue(d.impact.hasRole(0, admin) && d.nft.hasRole(0, admin) && d.nft.hasRole(pauser, admin));
        // separación de funciones
        assertFalse(d.market.hasRole(arb, admin) || d.market.hasRole(arb, merchantAdmin));
        assertFalse(d.registry.hasRole(moderator, admin) || d.registry.hasRole(moderator, arbiter));

        address dep = address(script);
        assertFalse(d.registry.hasRole(0, dep) || d.registry.hasRole(moderator, dep));
        assertFalse(d.catalog.hasRole(0, dep) || d.catalog.hasRole(pauser, dep));
        assertFalse(d.catalog.hasRole(params, dep));
        assertFalse(d.market.hasRole(0, dep) || d.market.hasRole(params, dep) || d.market.hasRole(arb, dep));
        assertFalse(d.impact.hasRole(0, dep) || d.nft.hasRole(0, dep) || d.nft.hasRole(pauser, dep));
    }

    /// @dev Una wallet cualquiera vende con las direcciones del script; el permiso de POR lo da el admin del token.
    function test_SaleWorksAfterDeployment() public {
        DeployCompraventa.Deployed memory d = _run();
        bytes32 minter = token.MINTER_ROLE();
        assertFalse(token.hasRole(minter, address(d.market)), "el deployer no es admin del token");
        vm.prank(stranger);
        uint256 id =
            d.catalog.createListing(ToKleanCatalogV2.Kind.Product, 1, 10 ether, 1, META, false, 0, false);
        vm.startPrank(buyer);
        token.setApprovalForAll(address(d.market), true);
        uint256 orderId = d.market.buy(id, 1, 10 ether);
        d.market.confirmReceived(orderId);
        vm.stopPrank();
        d.market.withdraw(stranger, 1);
        assertEq(token.balanceOf(stranger, 1), 9.8 ether);
        assertEq(uint8(d.market.getOrder(orderId).status), uint8(ToKleanMarketplace.OrderStatus.Completed));
    }

    function test_GrantsMinterWhenDeployerIsTokenAdmin() public {
        vm.prank(admin);
        token.grantRole(0, address(script));
        DeployCompraventa.Deployed memory d = _run();
        assertTrue(token.hasRole(token.MINTER_ROLE(), address(d.market)));
    }

    function test_RevertWhen_UnsafeConfiguration() public {
        DeployCompraventa.Cfg memory c = _cfg();
        c.arbiter = merchantAdmin;
        vm.expectRevert("DeployCompraventa: moderador y arbitro deben ser distintos");
        script.deploy(c, token, products, address(living));
        c = _cfg();
        c.admin = address(script);
        vm.expectRevert("DeployCompraventa: el deployer no conserva roles");
        script.deploy(c, token, products, address(living));
        vm.chainId(137);
        vm.expectRevert("DeployCompraventa: solo redes de prueba");
        script.deploy(_cfg(), token, products, address(living));
    }
}
