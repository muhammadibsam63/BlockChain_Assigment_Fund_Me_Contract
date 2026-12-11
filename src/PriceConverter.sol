// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @title PriceConverter
/// @notice Reusable helpers for converting between ETH and USD using a Chainlink price feed.
/// @dev All USD values returned by this library use 18 decimals (1 USD = 1e18).
///      Chainlink ETH/USD feeds typically report 8 decimals, so the library normalizes
///      whatever decimals the feed reports to 18 before doing any arithmetic.
library PriceConverter {
    /// @notice Target precision for all normalized prices and USD values.
    uint256 internal constant TARGET_DECIMALS = 18;

    /// @notice Maximum age of a price update before it is considered stale.
    uint256 internal constant STALENESS_THRESHOLD = 3 hours;

    /// @notice Thrown when the feed reports a zero or negative price.
    error PriceConverter__InvalidPrice(int256 price);

    /// @notice Thrown when the price was last updated longer ago than `STALENESS_THRESHOLD`.
    error PriceConverter__StalePrice(uint256 updatedAt);

    /// @notice Thrown when the round in which the answer was computed is older than the round it belongs to.
    error PriceConverter__IncompleteRound(uint80 roundId, uint80 answeredInRound);

    /// @notice Thrown when the feed reports more decimals than we can normalize safely.
    error PriceConverter__UnsupportedDecimals(uint8 decimals);

    /// @notice Reads the latest ETH/USD price and normalizes it to 18 decimals.
    /// @dev Validates the answer is positive, the round is complete, and the update is fresh.
    /// @param priceFeed The Chainlink AggregatorV3Interface to read from.
    /// @return price The ETH/USD price scaled to 18 decimals (e.g. $2,000 => 2000e18).
    function getPrice(AggregatorV3Interface priceFeed) internal view returns (uint256 price) {
        uint8 feedDecimals = priceFeed.decimals();
        if (feedDecimals > TARGET_DECIMALS) {
            revert PriceConverter__UnsupportedDecimals(feedDecimals);
        }

        (uint80 roundId, int256 answer,, uint256 updatedAt, uint80 answeredInRound) = priceFeed.latestRoundData();

        if (answer <= 0) {
            revert PriceConverter__InvalidPrice(answer);
        }
        if (answeredInRound < roundId) {
            revert PriceConverter__IncompleteRound(roundId, answeredInRound);
        }
        if (updatedAt == 0 || block.timestamp - updatedAt > STALENESS_THRESHOLD) {
            revert PriceConverter__StalePrice(updatedAt);
        }

        // Safe: answer was checked to be strictly positive above.
        uint256 rawPrice = uint256(answer);
        price = rawPrice * (10 ** (TARGET_DECIMALS - feedDecimals));
    }

    /// @notice Converts an amount of ETH (in wei) into its USD value.
    /// @dev Result = ethAmount * price / 1e18. Both inputs are 18-decimal fixed point,
    ///      so dividing by 1e18 once keeps the result at 18 decimals.
    /// @param ethAmount The amount of ETH in wei.
    /// @param priceFeed The Chainlink ETH/USD price feed.
    /// @return usdValue The USD value of `ethAmount`, with 18 decimals.
    function getConversionRate(uint256 ethAmount, AggregatorV3Interface priceFeed)
        internal
        view
        returns (uint256 usdValue)
    {
        uint256 ethPrice = getPrice(priceFeed);
        usdValue = (ethAmount * ethPrice) / 1e18;
    }

    /// @notice Converts a USD amount (18 decimals) into the ETH amount (wei) needed to reach it.
    /// @dev Rounds UP so that the returned amount always meets or exceeds the USD target.
    /// @param usdAmount The USD amount with 18 decimals.
    /// @param priceFeed The Chainlink ETH/USD price feed.
    /// @return ethAmount The minimum wei needed to reach `usdAmount`.
    function getEthAmountForUsd(uint256 usdAmount, AggregatorV3Interface priceFeed)
        internal
        view
        returns (uint256 ethAmount)
    {
        uint256 ethPrice = getPrice(priceFeed);
        // Ceiling division: (a * b + d - 1) / d
        ethAmount = (usdAmount * 1e18 + ethPrice - 1) / ethPrice;
    }
}
