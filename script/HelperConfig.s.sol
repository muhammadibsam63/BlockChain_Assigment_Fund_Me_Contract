// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {MockV3Aggregator} from "../test/mocks/MockV3Aggregator.sol";

/// @title HelperConfig
/// @notice Selects the correct Chainlink ETH/USD price feed for the active network.
/// @dev Sepolia uses the live Chainlink feed. Anvil (chainid 31337) deploys a mock feed.
///      Any other chain reverts so that an unknown network is never deployed to by accident.
contract HelperConfig is Script {
    /// @notice Chain ID for Ethereum Sepolia.
    uint256 public constant SEPOLIA_CHAIN_ID = 11155111;

    /// @notice Chain ID for local Anvil.
    uint256 public constant ANVIL_CHAIN_ID = 31337;

    /// @notice Chainlink ETH/USD price feed address on Sepolia.
    address public constant SEPOLIA_ETH_USD_PRICE_FEED = 0x694AA1769357215DE4FAC081bf1f309aDC325306;

    /// @notice Decimals used by Chainlink ETH/USD feeds.
    uint8 public constant MOCK_DECIMALS = 8;

    /// @notice Starting mock price: $2,000.00 with 8 decimals.
    int256 public constant MOCK_INITIAL_PRICE = 2000e8;

    /// @notice Network-specific settings.
    struct NetworkConfig {
        address priceFeed;
    }

    /// @notice Configuration for the network this script is running on.
    NetworkConfig public activeNetworkConfig;

    /// @notice Thrown when the current chain has no configuration.
    error HelperConfig__UnsupportedChain(uint256 chainId);

    constructor() {
        if (block.chainid == SEPOLIA_CHAIN_ID) {
            activeNetworkConfig = getSepoliaConfig();
        } else if (block.chainid == ANVIL_CHAIN_ID) {
            activeNetworkConfig = getOrCreateAnvilConfig();
        } else {
            revert HelperConfig__UnsupportedChain(block.chainid);
        }
    }

    /// @notice Returns the Sepolia Chainlink ETH/USD feed configuration.
    function getSepoliaConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({priceFeed: SEPOLIA_ETH_USD_PRICE_FEED});
    }

    /// @notice Deploys a mock ETH/USD feed on Anvil, or returns the already-deployed one.
    /// @dev Calls to `vm.startBroadcast` here are recorded so the mock deployment is included in the script run.
    function getOrCreateAnvilConfig() public returns (NetworkConfig memory) {
        if (activeNetworkConfig.priceFeed != address(0)) {
            return activeNetworkConfig;
        }

        vm.startBroadcast();
        MockV3Aggregator mockPriceFeed = new MockV3Aggregator(MOCK_DECIMALS, MOCK_INITIAL_PRICE);
        vm.stopBroadcast();

        return NetworkConfig({priceFeed: address(mockPriceFeed)});
    }
}
