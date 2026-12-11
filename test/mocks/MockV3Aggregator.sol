// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @title MockV3Aggregator
/// @notice Local stand-in for a Chainlink AggregatorV3 price feed, used on Anvil and in tests.
/// @dev Lets tests set any price and control the update timestamp to exercise staleness logic.
contract MockV3Aggregator is AggregatorV3Interface {
    uint256 public constant VERSION = 4;

    uint8 public immutable i_decimals;
    int256 public s_answer;
    uint80 public s_roundId;
    uint256 public s_updatedAt;

    /// @param decimals_ Number of decimals the feed reports (8 for ETH/USD).
    /// @param initialAnswer The starting price, expressed with `decimals_` precision.
    constructor(uint8 decimals_, int256 initialAnswer) {
        i_decimals = decimals_;
        _updateAnswer(initialAnswer);
    }

    /// @notice Updates the mocked price and marks the update as happening now.
    /// @param answer The new price with `i_decimals` precision.
    function updateAnswer(int256 answer) external {
        _updateAnswer(answer);
    }

    function _updateAnswer(int256 answer) internal {
        s_roundId++;
        s_answer = answer;
        s_updatedAt = block.timestamp;
    }

    function decimals() external view override returns (uint8) {
        return i_decimals;
    }

    function description() external pure override returns (string memory) {
        return "ETH / USD (mock)";
    }

    function version() external pure override returns (uint256) {
        return VERSION;
    }

    function getRoundData(uint80 _roundId)
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (_roundId, s_answer, s_updatedAt, s_updatedAt, _roundId);
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (s_roundId, s_answer, s_updatedAt, s_updatedAt, s_roundId);
    }
}
