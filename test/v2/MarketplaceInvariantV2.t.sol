// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {ToKleanCatalog} from "../../src/marketplace/ToKleanCatalog.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {MarketplaceHandler} from "../MarketplaceInvariant.t.sol";
import {MarketplaceV2Base} from "./BaseV2.t.sol";

/// @dev El handler de la V1 más ediciones de stock del vendedor y reembolsos que nunca deben fallar.
contract MarketplaceHandlerV2 is MarketplaceHandler {
    ToKleanCatalogV2 catV2;
    bool public refundFailed;

    constructor(ToKleanMarketplace m_, ToKleanCatalogV2 cat_, address[] memory actors_, address arbiter_)
        MarketplaceHandler(m_, ToKleanCatalog(address(cat_)), actors_, arbiter_)
    {
        catV2 = cat_;
    }

    function edit(uint256 listingSeed, uint32 stock) external {
        uint256 id = (listingSeed % cat.listingCount()) + 1;
        ToKleanCatalog.Listing memory l = cat.getListing(id);
        stock = uint32(bound(stock, 0, catV2.MAX_STOCK()));
        vm.prank(l.seller);
        catV2.updateListing(id, l.price, l.stock, stock, "ipfs://e");
        ++ok["edit"];
    }

    /// @dev Todo pedido pagado y no enviado a tiempo se reembolsa, sin importar cómo se editó la publicación.
    function refundOverdue(uint256 seed) external {
        uint256 id = _pick(seed, ToKleanMarketplace.OrderStatus.Paid);
        if (id == 0) return;
        ToKleanMarketplace.Order memory o = m.getOrder(id);
        if (block.timestamp < o.deadline) vm.warp(o.deadline);
        vm.prank(o.buyer);
        try m.refundUnshipped(id) {
            ++ok["refundOverdue"];
        } catch {
            refundFailed = true;
        }
    }
}

/// @dev Los invariantes de `MarketplaceInvariantTest` (V1) sobre el catálogo V2, con ediciones y reembolsos.
contract MarketplaceInvariantOnCatalogV2 is StdInvariant, MarketplaceV2Base {
    MarketplaceHandlerV2 handler;
    address[] actors;

    function setUp() public virtual override {
        super.setUp();
        actors.push(seller);
        actors.push(buyer);
        actors.push(makeAddr("buyer2"));
        actors.push(makeAddr("buyer3"));
        _fundBuyer(actors[2], 1_000 ether);
        _fundBuyer(actors[3], 1_000 ether);

        // Dos publicaciones, una en cada medio de pago
        _list(10 ether, 1_000);
        vm.prank(seller);
        catalog.createListing(ToKleanCatalog.Kind.Service, REC, 7 ether, 1_000, META, false, 0);

        // El handler hereda de MarketplaceBase: sólo se usan sus helpers de prank/bound, no su estado propio
        handler = new MarketplaceHandlerV2(market, catalogV2, actors, arbiter);
        targetContract(address(handler));
        bytes4[] memory selectors = new bytes4[](14);
        selectors[0] = handler.buy.selector;
        selectors[1] = handler.ship.selector;
        selectors[2] = handler.confirm.selector;
        selectors[3] = handler.dispute.selector;
        selectors[4] = handler.resolve.selector;
        selectors[5] = handler.sellerRefund.selector;
        selectors[6] = handler.timeoutRelease.selector;
        selectors[7] = handler.refundUnshipped.selector;
        selectors[8] = handler.disputeTimeout.selector;
        selectors[9] = handler.withdraw.selector;
        selectors[10] = handler.withdrawTreasury.selector;
        selectors[11] = handler.warp.selector;
        selectors[12] = handler.edit.selector;
        selectors[13] = handler.refundOverdue.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    /// @dev Todo token en el contrato es pago en escrow de un pedido abierto o saldo acreditado a alguien.
    function _owed(uint256 id) internal view returns (uint256 owed) {
        for (uint256 i = 0; i < actors.length; ++i) {
            owed += market.claimable(actors[i], id);
        }
        owed += market.claimable(treasury, id);
        uint256 n = market.orderCount();
        for (uint256 i = 1; i <= n; ++i) {
            ToKleanMarketplace.Order memory o = market.getOrder(i);
            if (
                o.paymentId == id
                    && (o.status == ToKleanMarketplace.OrderStatus.Paid
                        || o.status == ToKleanMarketplace.OrderStatus.Shipped
                        || o.status == ToKleanMarketplace.OrderStatus.Disputed)
            ) owed += o.amount;
        }
    }

    function invariant_MarketplaceIsExactlyFullyBacked() public view {
        assertEq(token.balanceOf(address(market), TKN), _owed(TKN), "TKN");
        assertEq(token.balanceOf(address(market), REC), _owed(REC), "REC");
    }

    function invariant_OpenOrdersMatchListingCounters() public view {
        uint256 n = catalog.listingCount();
        uint256 totalOpen;
        for (uint256 i = 1; i <= n; ++i) {
            totalOpen += catalog.getListing(i).openOrders;
        }
        uint256 open;
        for (uint256 i = 1; i <= market.orderCount(); ++i) {
            ToKleanMarketplace.OrderStatus s = market.getOrder(i).status;
            if (
                s == ToKleanMarketplace.OrderStatus.Paid || s == ToKleanMarketplace.OrderStatus.Shipped
                    || s == ToKleanMarketplace.OrderStatus.Disputed
            ) ++open;
        }
        assertEq(totalOpen, open);
    }

    function invariant_OverdueRefundsNeverFail() public view {
        assertFalse(handler.refundFailed());
    }

    /// @dev Evita que el invariante anterior pase sin haber probado nada.
    function test_HandlerEditsAndRefunds() public {
        handler.buy(0, 1, 2);
        handler.edit(0, type(uint32).max);
        handler.refundOverdue(0);
        assertEq(handler.ok("edit"), 1);
        assertEq(handler.ok("refundOverdue"), 1);
    }
}
