// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Script, console2} from "forge-std/Script.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {ToKleanToken} from "../src/token/ToKleanToken.sol";
import {CircularProductNFT} from "../src/CircularProductNFT.sol";
import {ToKleanMerchantRegistry} from "../src/marketplace/ToKleanMerchantRegistry.sol";
import {ToKleanCatalog} from "../src/marketplace/ToKleanCatalog.sol";
import {ToKleanMarketplace} from "../src/marketplace/ToKleanMarketplace.sol";
import {ProductImpact} from "../src/marketplace/ProductImpact.sol";
import {ProductNFT} from "../src/marketplace/ProductNFT.sol";
import {OpenSellerRegistry} from "../src/v2/OpenSellerRegistry.sol";
import {ToKleanCatalogV2} from "../src/v2/ToKleanCatalogV2.sol";

/// @notice Fase 1 de la compraventa (openspec/changes/compraventa-p2p-tkln): registro abierto, catálogo V2, marketplace,
///         `ProductImpact` y `ProductNFT`, sobre el token y los pasaportes ya desplegados. Deja TKLN como único pago.
/// @dev Requiere aprobación explícita del usuario antes de usarlo en una red pública, y haber pausado y cerrado la V1
///      según `design.md`. Sólo admite Sepolia y la red local. Lee deployments/<chainId>.json y agrega claves nuevas; las de la V1
///      no se tocan, porque sus NFT y QR se siguen leyendo.
///
///      Variables (todas obligatorias salvo las tres últimas):
///        PRIVATE_KEY              deployer; termina sin ningún rol
///        ADMIN_ADDRESS            dueño de los contratos, distinto del deployer
///        MERCHANT_ADMIN_ADDRESS   modera y suspende wallets, distinto del admin
///        ARBITER_ADDRESS          resuelve disputas, distinto del admin y del moderador
///        TREASURY_ADDRESS         recibe las comisiones (por defecto ADMIN_ADDRESS)
///        MARKETPLACE_FEE_BPS      200 = 2 %
///        MARKETPLACE_POR_BPS      0 por defecto: no se emite POR ni se concede `MINTER_ROLE`. Con POR, dos wallets del
///                                 mismo dueño pueden revenderse un pasaporte y emitir POR en cada vuelta.
///
///      El catálogo y el marketplace rozan el tope de gas de Sepolia: mide con `eth_estimateGas` antes de transmitir.
contract DeployCompraventa is Script {
    struct Cfg {
        address admin;
        address merchantAdmin;
        address arbiter;
        address treasury;
        uint256 feeBps; // sin truncar: `_deploy` valida el rango antes de convertir
        uint256 porBps;
    }

    struct Deployed {
        OpenSellerRegistry registry;
        ToKleanCatalogV2 catalog;
        ToKleanMarketplace market;
        ProductImpact impact;
        ProductNFT nft;
    }

    function run() external returns (Deployed memory d) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address admin = vm.envAddress("ADMIN_ADDRESS");
        Cfg memory c = Cfg({
            admin: admin,
            merchantAdmin: vm.envAddress("MERCHANT_ADMIN_ADDRESS"),
            arbiter: vm.envAddress("ARBITER_ADDRESS"),
            treasury: vm.envOr("TREASURY_ADDRESS", admin),
            feeBps: vm.envOr("MARKETPLACE_FEE_BPS", uint256(200)),
            porBps: vm.envOr("MARKETPLACE_POR_BPS", uint256(0))
        });

        string memory path = string.concat("deployments/", vm.toString(block.chainid), ".json");
        string memory json = vm.readFile(path);
        ToKleanToken token = ToKleanToken(vm.parseJsonAddress(json, ".ToKleanToken"));
        CircularProductNFT products = CircularProductNFT(vm.parseJsonAddress(json, ".CircularProductNFT"));
        address living = vm.keyExistsJson(json, ".LivingProduct")
            ? vm.parseJsonAddress(json, ".LivingProduct")
            : address(0);
        uint256 startBlock = block.number;

        vm.startBroadcast(pk);
        d = _deploy(c, deployer, token, products, living);
        vm.stopBroadcast();

        // Una simulación (sin --broadcast) no debe dejar direcciones falsas en deployments/.
        if (vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)) {
            vm.writeJson(vm.toString(address(d.registry)), path, ".OpenSellerRegistry");
            vm.writeJson(vm.toString(address(d.catalog)), path, ".ToKleanCatalogV2");
            vm.writeJson(vm.toString(address(d.market)), path, ".ToKleanMarketplaceV2");
            vm.writeJson(vm.toString(address(d.impact)), path, ".ProductImpactV2");
            vm.writeJson(vm.toString(address(d.nft)), path, ".ProductNFTV2");
            vm.writeJson(vm.toString(startBlock), path, ".compraventaStartBlock");
        }

        console2.log("OpenSellerRegistry ", address(d.registry));
        console2.log("ToKleanCatalogV2   ", address(d.catalog));
        console2.log("ToKleanMarketplace ", address(d.market));
        console2.log("ProductImpact      ", address(d.impact));
        console2.log("ProductNFT         ", address(d.nft));
        if (c.porBps != 0 && !token.hasRole(token.MINTER_ROLE(), address(d.market))) {
            console2.log("PENDIENTE: el admin del token debe conceder MINTER_ROLE al marketplace (POR)");
        }
    }

    /// @dev Despliega, cablea y cede los roles. `deployer` es quien ejecuta (en las pruebas, el propio contrato).
    function _deploy(
        Cfg memory c,
        address deployer,
        ToKleanToken token,
        CircularProductNFT products,
        address living
    ) internal returns (Deployed memory d) {
        require(
            block.chainid == 11155111 || block.chainid == 31337, "DeployCompraventa: solo Sepolia o red local"
        );
        require(
            c.admin != address(0) && c.merchantAdmin != address(0) && c.arbiter != address(0)
                && c.treasury != address(0),
            "DeployCompraventa: falta una cuenta"
        );
        require(
            c.admin != deployer && c.merchantAdmin != deployer && c.arbiter != deployer,
            "DeployCompraventa: el deployer no conserva roles"
        );
        require(
            c.merchantAdmin != c.arbiter && c.admin != c.arbiter && c.admin != c.merchantAdmin,
            "DeployCompraventa: admin, moderador y arbitro deben ser distintos"
        );
        require(c.feeBps <= 1000, "DeployCompraventa: comision sobre 10 %");
        require(c.porBps <= 5000, "DeployCompraventa: POR sobre 50 %");

        d.registry = new OpenSellerRegistry(deployer);
        // Catálogo y marketplace se usan sin cambiar su código: sólo consultan al registro por su interfaz.
        ToKleanMerchantRegistry registry = ToKleanMerchantRegistry(address(d.registry));
        d.catalog = new ToKleanCatalogV2(products, registry, deployer);
        d.market = new ToKleanMarketplace(
            token,
            ToKleanCatalog(address(d.catalog)),
            registry,
            deployer,
            c.treasury,
            uint16(c.feeBps),
            uint16(c.porBps)
        );
        d.impact = new ProductImpact(
            d.market, vm.computeCreateAddress(deployer, vm.getNonce(deployer) + 1), c.admin
        );
        d.nft = new ProductNFT(d.market, d.impact, c.admin); // revierte si la dirección calculada no coincide

        d.catalog.setMarketplace(address(d.market));
        if (living != address(0)) d.catalog.setLiving(living);
        d.catalog.setAcceptedPayment(2, false); // el constructor habilita REC: sólo se paga en TKLN (id 1)
        d.registry.grantRole(d.registry.MARKETPLACE_ROLE(), address(d.market));
        if (c.porBps != 0 && token.hasRole(token.DEFAULT_ADMIN_ROLE(), deployer)) {
            token.grantRole(token.MINTER_ROLE(), address(d.market));
        }

        _handOver(d, c, deployer);
        _verify(d, c, deployer, token);
    }

    /// @dev Comprueba el estado final: si algo no cuadra, la simulación revierte y no se transmite nada.
    function _verify(Deployed memory d, Cfg memory c, address deployer, ToKleanToken token) private view {
        bytes32 moderator = d.registry.MERCHANT_ADMIN_ROLE();
        bytes32 arbiter = d.market.ARBITER_ROLE();
        bytes32 params = d.market.PARAMETERS_ROLE();
        bytes32 pauser = d.catalog.PAUSER_ROLE();
        address[5] memory all =
            [address(d.registry), address(d.catalog), address(d.market), address(d.impact), address(d.nft)];
        bytes32[5] memory roles = [bytes32(0), moderator, arbiter, params, pauser];
        for (uint256 i; i < all.length; ++i) {
            require(IAccessControl(all[i]).hasRole(0, c.admin), "DeployCompraventa: admin sin control");
            for (uint256 j; j < roles.length; ++j) {
                require(
                    !IAccessControl(all[i]).hasRole(roles[j], deployer), "DeployCompraventa: deployer con rol"
                );
            }
        }
        require(
            d.registry.hasRole(moderator, c.merchantAdmin) && !d.registry.hasRole(moderator, c.admin)
                && d.registry.hasRole(d.registry.MARKETPLACE_ROLE(), address(d.market)),
            "DeployCompraventa: roles del registro"
        );
        require(
            d.market.hasRole(arbiter, c.arbiter) && !d.market.hasRole(arbiter, c.admin)
                && d.market.hasRole(params, c.admin),
            "DeployCompraventa: roles del marketplace"
        );
        require(
            d.catalog.hasRole(pauser, c.admin) && d.catalog.hasRole(params, c.admin)
                && d.nft.hasRole(pauser, c.admin),
            "DeployCompraventa: roles de pausa y parametros"
        );
        require(
            d.catalog.acceptedPayment(1) && !d.catalog.acceptedPayment(2) && !d.catalog.acceptedPayment(3),
            "DeployCompraventa: medios de pago"
        );
        require(
            c.porBps != 0 || !token.hasRole(token.MINTER_ROLE(), address(d.market)),
            "DeployCompraventa: marketplace con MINTER_ROLE"
        );
    }

    function _handOver(Deployed memory d, Cfg memory c, address deployer) private {
        d.registry.grantRole(d.registry.MERCHANT_ADMIN_ROLE(), c.merchantAdmin);
        d.registry.grantRole(0, c.admin);
        d.catalog.grantRole(d.catalog.PAUSER_ROLE(), c.admin);
        d.catalog.grantRole(d.catalog.PARAMETERS_ROLE(), c.admin);
        d.catalog.grantRole(0, c.admin);
        d.market.grantRole(d.market.ARBITER_ROLE(), c.arbiter);
        d.market.grantRole(d.market.PARAMETERS_ROLE(), c.admin);
        d.market.grantRole(0, c.admin);

        d.registry.renounceRole(d.registry.MERCHANT_ADMIN_ROLE(), deployer);
        d.registry.renounceRole(0, deployer);
        d.catalog.renounceRole(d.catalog.PAUSER_ROLE(), deployer);
        d.catalog.renounceRole(d.catalog.PARAMETERS_ROLE(), deployer);
        d.catalog.renounceRole(0, deployer);
        d.market.renounceRole(d.market.ARBITER_ROLE(), deployer);
        d.market.renounceRole(d.market.PARAMETERS_ROLE(), deployer);
        d.market.renounceRole(0, deployer);
    }
}
