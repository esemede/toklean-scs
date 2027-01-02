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
        return DeployCompraventa.Cfg(admin, merchantAdmin, arbiter, treasury, FEE, 0);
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

    /// @dev Sin POR, el marketplace no recibe `MINTER_ROLE` aunque el deployer pudiera darlo.
    function test_MinterOnlyWhenPorIsEnabled() public {
        vm.prank(admin);
        token.grantRole(0, address(script));
        DeployCompraventa.Deployed memory d = _run();
        bytes32 minter = token.MINTER_ROLE();
        assertEq(d.market.porRewardBps(), 0);
        assertFalse(token.hasRole(minter, address(d.market)));

        DeployCompraventa.Cfg memory c = _cfg();
        c.porBps = POR_BPS;
        d = script.deploy(c, token, products, address(living));
        assertEq(d.market.porRewardBps(), POR_BPS);
        assertTrue(token.hasRole(minter, address(d.market)));
    }

    /// @dev Auditoría H3: dos wallets del mismo dueño emitían POR revendiéndose un pasaporte.
    function test_ResellingAPassportEmitsNoPor() public {
        DeployCompraventa.Deployed memory d = _run();
        uint256 passport = _certifiedProduct(stranger);
        _fundBuyer(stranger, 1 ether);
        (address s, address b) = (stranger, buyer);
        vm.prank(s);
        token.setApprovalForAll(address(d.market), true);
        vm.prank(b);
        token.setApprovalForAll(address(d.market), true);
        for (uint256 i; i < 4; ++i) {
            vm.startPrank(s);
            products.approve(address(d.catalog), passport);
            uint256 id = d.catalog
                .createListing(ToKleanCatalogV2.Kind.Product, 1, 0.5 ether, 1, META, true, passport, false);
            vm.stopPrank();
            vm.startPrank(b);
            d.market.confirmReceived(d.market.buy(id, 1, 0.5 ether));
            vm.stopPrank();
            d.market.withdraw(s, 1);
            (s, b) = (b, s);
        }
        assertEq(products.ownerOf(passport), stranger);
        assertEq(token.totalSupply(3), 0);
    }

    function _expectRejected(DeployCompraventa.Cfg memory c, string memory reason) internal {
        vm.expectRevert(bytes(reason));
        script.deploy(c, token, products, address(living));
    }

    /// @dev Auditoría H12.
    function test_RevertWhen_UnsafeConfiguration() public {
        string memory same = "DeployCompraventa: admin, moderador y arbitro deben ser distintos";
        DeployCompraventa.Cfg memory c = _cfg();
        c.arbiter = merchantAdmin;
        _expectRejected(c, same);
        c = _cfg();
        c.arbiter = admin;
        _expectRejected(c, same);
        c = _cfg();
        c.merchantAdmin = admin;
        _expectRejected(c, same);
        c = _cfg();
        c.admin = address(script);
        _expectRejected(c, "DeployCompraventa: el deployer no conserva roles");
        // Al convertirse a uint16, 65.736 pasaba a ser 200, y 65.536, 0
        c = _cfg();
        c.feeBps = 65_736;
        _expectRejected(c, "DeployCompraventa: comision sobre 10 %");
        c = _cfg();
        c.porBps = 65_536;
        _expectRejected(c, "DeployCompraventa: POR sobre 50 %");
    }

    function test_RevertWhen_ChainIsNotAllowed() public {
        uint256[4] memory ids = [uint256(1), 100, 137, 59144];
        for (uint256 i; i < ids.length; ++i) {
            vm.chainId(ids[i]);
            _expectRejected(_cfg(), "DeployCompraventa: solo Sepolia o red local");
        }
        vm.chainId(11155111);
        _run();
    }
}
