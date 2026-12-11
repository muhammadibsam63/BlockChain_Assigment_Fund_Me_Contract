// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FundMe} from "../src/FundMe.sol";
import {HelperConfig} from "./HelperConfig.s.sol";

/// @title DeployFundMe
/// @notice Deploys FundMe using the price feed chosen by HelperConfig for the active network.
/// @dev Run on Anvil with `forge script script/DeployFundMe.s.sol --rpc-url http://127.0.0.1:8545 --broadcast`.
///      Run on Sepolia with the commands documented in the README.
contract DeployFundMe is Script {
    /// @notice Deploys FundMe and returns the deployed instance.
    function run() external returns (FundMe) {
        HelperConfig helperConfig = new HelperConfig();
        (address priceFeed) = helperConfig.activeNetworkConfig();

        vm.startBroadcast();
        FundMe fundMe = new FundMe(priceFeed);
        vm.stopBroadcast();

        return fundMe;
    }
}
