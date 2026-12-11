// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FundMe} from "../src/FundMe.sol";

/// @title FundFundMe
/// @notice Sends the minimum required ETH to a deployed FundMe contract.
/// @dev Reads the contract address from the FUNDME_ADDRESS environment variable.
contract FundFundMe is Script {
    /// @notice Extra wei sent on top of the entrance fee to absorb small price movements.
    uint256 public constant SEND_BUFFER = 1e15;

    function run() external {
        address fundMeAddress = vm.envAddress("FUNDME_ADDRESS");
        FundMe fundMe = FundMe(payable(fundMeAddress));

        uint256 amount = fundMe.getEntranceFee() + SEND_BUFFER;

        vm.startBroadcast();
        fundMe.fund{value: amount}();
        vm.stopBroadcast();
    }
}

/// @title WithdrawFundMe
/// @notice Withdraws all funds from a deployed FundMe contract. Must be run with the owner's key.
/// @dev Reads the contract address from the FUNDME_ADDRESS environment variable.
contract WithdrawFundMe is Script {
    function run() external {
        address fundMeAddress = vm.envAddress("FUNDME_ADDRESS");
        FundMe fundMe = FundMe(payable(fundMeAddress));

        vm.startBroadcast();
        fundMe.cheaperWithdraw();
        vm.stopBroadcast();
    }
}
