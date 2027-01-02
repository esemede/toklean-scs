// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {ToKleanToken} from "../src/token/ToKleanToken.sol";
import {P2PEscrow} from "../src/v2/P2PEscrow.sol";
import {ISellerStatus} from "../src/v2/interfaces/ISellerStatus.sol";

/// @notice Fase 2 de la compraventa (openspec/changes/compraventa-p2p-tkln): despliega `P2PEscrow`.
/// @dev Requiere aprobación explícita del usuario antes de usarlo en una red pública, y haber desplegado la fase 1. Lee
///      `ToKleanToken` y `OpenSellerRegistry` de deployments/<chainId>.json y agrega `P2PEscrow` y `p2pStartBlock`.
///
///      Variables (todas obligatorias):
///        PRIVATE_KEY              deployer; nunca recibe roles
///        ADMIN_ADDRESS            administra, pausa y ajusta límites
///        P2P_ARBITER_ADDRESS      resuelve disputas
///        P2P_ESCALATION_ADDRESS   resuelve las que superan 14 días
///      Las cuatro cuentas deben ser distintas. `P2PEscrow` no necesita ningún rol en el token.
///      Su creación ocupa casi todo el tope de gas de Sepolia: mide con `eth_estimateGas` antes de transmitir.
contract DeployP2P is Script {
    function run() external returns (P2PEscrow p2p) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address admin = vm.envAddress("ADMIN_ADDRESS");
        address arbiter = vm.envAddress("P2P_ARBITER_ADDRESS");
        address escalation = vm.envAddress("P2P_ESCALATION_ADDRESS");
        string memory path = string.concat("deployments/", vm.toString(block.chainid), ".json");
        string memory json = vm.readFile(path);
        ToKleanToken token = ToKleanToken(vm.parseJsonAddress(json, ".ToKleanToken"));
        ISellerStatus registry = ISellerStatus(vm.parseJsonAddress(json, ".OpenSellerRegistry"));
        uint256 startBlock = block.number;

        vm.startBroadcast(pk);
        p2p = _deploy(vm.addr(pk), token, registry, admin, arbiter, escalation);
        vm.stopBroadcast();

        // Una simulación (sin --broadcast) no debe dejar direcciones falsas en deployments/.
        if (vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)) {
            vm.writeJson(vm.toString(address(p2p)), path, ".P2PEscrow");
            vm.writeJson(vm.toString(startBlock), path, ".p2pStartBlock");
        }
        console2.log("P2PEscrow", address(p2p));
    }

    /// @dev El constructor ya rechaza otras redes y que admin, árbitro y escalamiento coincidan.
    function _deploy(
        address deployer,
        ToKleanToken token,
        ISellerStatus registry,
        address admin,
        address arbiter,
        address escalation
    ) internal returns (P2PEscrow p2p) {
        require(
            deployer != admin && deployer != arbiter && deployer != escalation,
            "DeployP2P: el deployer no conserva roles"
        );
        require(address(token).code.length != 0, "DeployP2P: token sin codigo");
        // Sólo el registro abierto habilita a una cuenta sin actividad: con el de la V1 casi nadie podría operar.
        require(
            address(registry).code.length != 0 && registry.isApproved(address(0)),
            "DeployP2P: no es OpenSellerRegistry"
        );

        p2p = new P2PEscrow(token, registry, admin, arbiter, escalation);

        bytes32 arb = p2p.ARBITER_ROLE();
        bytes32 esc = p2p.ESCALATION_ROLE();
        bytes32 params = p2p.PARAMETERS_ROLE();
        bytes32 pauser = p2p.PAUSER_ROLE();
        require(
            p2p.hasRole(0, admin) && p2p.hasRole(params, admin) && p2p.hasRole(pauser, admin)
                && p2p.hasRole(arb, arbiter) && p2p.hasRole(esc, escalation),
            "DeployP2P: faltan roles"
        );
        require(
            !p2p.hasRole(0, deployer) && !p2p.hasRole(params, deployer) && !p2p.hasRole(pauser, deployer)
                && !p2p.hasRole(arb, deployer) && !p2p.hasRole(esc, deployer),
            "DeployP2P: deployer con rol"
        );
        require(
            !token.hasRole(token.MINTER_ROLE(), address(p2p)) && !token.hasRole(0, address(p2p)),
            "DeployP2P: P2PEscrow con rol en el token"
        );
    }
}
