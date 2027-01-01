// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {CircularProductNFT} from "../../src/CircularProductNFT.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {LivingProduct, IProductPassport} from "../../src/marketplace/LivingProduct.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {MarketplaceV2Base} from "./BaseV2.t.sol";

/// @dev Publica, vende, reembolsa, disputa y entrega pasaportes, con pausas del contrato de pasaportes entre medio.
contract PassportHandler is Test {
    ToKleanCatalogV2 cat;
    ToKleanMarketplace m;
    CircularProductNFT products;
    address admin;
    address arbiter;
    address[2] traders;
    uint256[] passports;
    mapping(bytes32 => uint256) public ok;

    constructor(
        ToKleanCatalogV2 cat_,
        ToKleanMarketplace m_,
        address admin_,
        address arbiter_,
        address[2] memory traders_,
        uint256[] memory passports_
    ) {
        cat = cat_;
        m = m_;
        products = cat_.products();
        admin = admin_;
        arbiter = arbiter_;
        traders = traders_;
        passports = passports_;
    }

    function togglePause() external {
        bool paused = products.paused();
        vm.prank(admin);
        paused ? products.unpause() : products.pause();
    }

    /// @dev Publica el dueño actual; los dos comercian entre sí, así que un pasaporte se revende varias veces.
    function list(uint256 seed) external {
        uint256 id = passports[seed % passports.length];
        address owner = products.ownerOf(id);
        if (owner != traders[0] && owner != traders[1]) return;
        address living = cat.living();
        bool toLiving = LivingProduct(living).getUnit(id).producer != address(0);
        vm.startPrank(owner);
        try products.approve(address(cat), id) {
            try cat.createListing(
                ToKleanCatalogV2.Kind.Product, 1, 1 ether, 1, "ipfs://l", true, id, toLiving
            ) {
                ++ok["list"];
            } catch {}
        } catch {}
        vm.stopPrank();
    }

    function close(uint256 seed) external {
        uint256 id = _listing(seed);
        if (id == 0) return;
        vm.prank(cat.getListing(id).seller);
        try cat.closeListing(id) {
            ++ok["close"];
        } catch {}
    }

    function buy(uint256 seed) external {
        uint256 id = _listing(seed);
        if (id == 0) return;
        vm.prank(cat.getListing(id).seller == traders[0] ? traders[1] : traders[0]);
        try m.buy(id, 1, 1 ether) {
            ++ok["buy"];
        } catch {}
    }

    /// @dev Termina un pedido por cada una de las vías posibles.
    function finish(uint256 seed, uint8 how) external {
        uint256 n = m.orderCount();
        if (n == 0) return;
        uint256 id = (seed % n) + 1;
        ToKleanMarketplace.Order memory o = m.getOrder(id);
        if (o.status != ToKleanMarketplace.OrderStatus.Paid) return;
        how = how % 5;
        if (how == 0) {
            vm.prank(o.seller);
            m.refundBySeller(id);
            ++ok["refund"];
            return;
        }
        if (how == 1) {
            vm.prank(o.buyer);
            m.confirmReceived(id);
            ++ok["deliver"];
            return;
        }
        vm.prank(o.seller);
        m.markShipped(id, "ipfs://t");
        if (how == 2) {
            skip(m.confirmWindow());
            m.releaseAfterTimeout(id);
            ++ok["deliver"];
            return;
        }
        vm.prank(o.buyer);
        m.openDispute(id, "ipfs://r");
        vm.prank(arbiter);
        m.resolveDispute(id, 5_000, how == 3, "ipfs://x");
        ++ok["dispute"];
    }

    function complete(uint256 seed) external {
        uint256 id = _listing(seed);
        if (id == 0) return;
        try cat.completeDelivery(id) {
            ++ok["complete"];
        } catch {}
    }

    function _listing(uint256 seed) internal view returns (uint256) {
        uint256 n = cat.listingCount();
        return n == 0 ? 0 : (seed % n) + 1;
    }
}

contract PassportCustodyInvariantV2 is StdInvariant, MarketplaceV2Base {
    PassportHandler handler;

    function setUp() public virtual override {
        super.setUp();
        LivingProduct living = new LivingProduct(IProductPassport(address(products)));
        vm.prank(admin);
        catalogV2.setLiving(address(living));
        _approveMerchant(buyer);
        _fundBuyer(seller, 1_000 ether);

        uint256[] memory passports = new uint256[](4);
        for (uint256 i; i < 4; ++i) {
            passports[i] = _certifiedProduct(seller);
        }
        vm.prank(manufacturer);
        living.register(passports[0], vm.addr(1), "ipfs://living");
        handler = new PassportHandler(catalogV2, market, admin, arbiter, [seller, buyer], passports);
        targetContract(address(handler));
    }

    /// @dev Entrega pendiente ⇒ el catálogo custodia ese pasaporte y su publicación está cerrada.
    function invariant_PendingDeliveryIsInCustody() public view {
        uint256 n = catalogV2.listingCount();
        for (uint256 id = 1; id <= n; ++id) {
            if (catalogV2.pendingDelivery(id) == address(0)) continue;
            ToKleanCatalogV2.Listing memory l = catalogV2.getListing(id);
            assertEq(products.ownerOf(l.productTokenId), address(catalogV2));
            assertEq(uint8(l.status), uint8(ToKleanCatalogV2.Status.Closed));
            assertFalse(l.nftEscrowed);
        }
    }

    /// @dev Cada pasaporte en custodia responde a una sola causa: una publicación abierta o una entrega pendiente.
    function invariant_CustodyHasExactlyOneClaim() public view {
        uint256 n = catalogV2.listingCount();
        uint256 claims;
        for (uint256 id = 1; id <= n; ++id) {
            if (catalogV2.getListing(id).nftEscrowed) ++claims;
            if (catalogV2.pendingDelivery(id) != address(0)) ++claims;
        }
        assertEq(products.balanceOf(address(catalogV2)), claims);
    }

    /// @dev El handler recorre de verdad la entrega pendiente y la reventa posterior.
    function test_HandlerReachesPendingDelivery() public {
        handler.list(1);
        handler.buy(0);
        handler.togglePause();
        handler.finish(0, 1);
        assertEq(catalogV2.pendingDelivery(1), buyer);
        invariant_PendingDeliveryIsInCustody();
        invariant_CustodyHasExactlyOneClaim();
        handler.complete(0);
        assertEq(handler.ok("complete"), 0, "en pausa");
        handler.togglePause();
        handler.complete(0);
        assertEq(handler.ok("complete"), 1);
        handler.list(1);
        assertEq(handler.ok("list"), 2);
        handler.complete(0);
        assertEq(handler.ok("complete"), 1, "no se repite");
        invariant_CustodyHasExactlyOneClaim();
    }
}
