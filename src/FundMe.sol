// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {PriceConverter} from "./PriceConverter.sol";

/// @title FundMe
/// @author Assignment project
/// @notice A crowdfunding contract where anyone can send ETH worth at least a minimum USD amount.
///         Only the owner can withdraw the collected funds.
/// @dev Uses a Chainlink ETH/USD feed for pricing, custom errors for gas-efficient reverts,
///      the checks-effects-interactions pattern, and OpenZeppelin's ReentrancyGuard on withdrawals.
contract FundMe is ReentrancyGuard {
    using PriceConverter for uint256;

    /// @notice Minimum contribution, in USD with 18 decimals (5 USD).
    uint256 public constant MINIMUM_USD = 5e18;

    /// @notice Address that deployed the contract and may withdraw funds.
    address private immutable i_owner;

    /// @notice Chainlink ETH/USD price feed used for conversions.
    AggregatorV3Interface private immutable i_priceFeed;

    /// @notice Unique funder addresses in the order they first funded.
    address[] private s_funders;

    /// @notice Total ETH (wei) each address has funded since the last withdrawal.
    mapping(address funder => uint256 amountFunded) private s_addressToAmountFunded;

    /// @notice Emitted when an address funds the contract.
    event Funded(address indexed funder, uint256 amount);

    /// @notice Emitted when the owner withdraws the full balance.
    event Withdrawn(address indexed owner, uint256 amount);

    /// @notice Thrown when a caller other than the owner attempts an owner-only action.
    error FundMe__NotOwner();

    /// @notice Thrown when a contribution is below the USD minimum.
    /// @param providedUsd The USD value of the sent ETH (18 decimals).
    /// @param requiredUsd The minimum USD value (18 decimals).
    error FundMe__NotEnoughETH(uint256 providedUsd, uint256 requiredUsd);

    /// @notice Thrown when `fund()` is called with zero ETH.
    error FundMe__ZeroValue();

    /// @notice Thrown when a withdrawal is attempted but the contract holds no ETH.
    error FundMe__NoFunds();

    /// @notice Thrown when the ETH transfer during withdrawal fails.
    error FundMe__WithdrawFailed();

    /// @notice Restricts a function to the owner.
    modifier onlyOwner() {
        if (msg.sender != i_owner) {
            revert FundMe__NotOwner();
        }
        _;
    }

    /// @param priceFeed Address of the Chainlink ETH/USD AggregatorV3 price feed for the current network.
    constructor(address priceFeed) {
        i_owner = msg.sender;
        i_priceFeed = AggregatorV3Interface(priceFeed);
    }

    /// @notice Allows plain ETH transfers to the contract to count as funding.
    receive() external payable {
        fund();
    }

    /// @notice Funds the contract with ETH. The sent value must be worth at least `MINIMUM_USD`.
    /// @dev Records the funder once, on their first contribution, to avoid duplicate entries.
    function fund() public payable {
        if (msg.value == 0) {
            revert FundMe__ZeroValue();
        }

        uint256 usdValue = msg.value.getConversionRate(i_priceFeed);
        if (usdValue < MINIMUM_USD) {
            revert FundMe__NotEnoughETH(usdValue, MINIMUM_USD);
        }

        // Effects
        if (s_addressToAmountFunded[msg.sender] == 0) {
            s_funders.push(msg.sender);
        }
        s_addressToAmountFunded[msg.sender] += msg.value;

        emit Funded(msg.sender, msg.value);
    }

    /// @notice Withdraws the entire contract balance to the owner.
    /// @dev Resets all funder records with a loop over storage. Use `cheaperWithdraw()` for lower gas.
    function withdraw() public onlyOwner nonReentrant {
        uint256 balance = address(this).balance;
        if (balance == 0) {
            revert FundMe__NoFunds();
        }

        // Effects: clear all state before the external call
        uint256 fundersLength = s_funders.length;
        for (uint256 i = 0; i < fundersLength; i++) {
            s_addressToAmountFunded[s_funders[i]] = 0;
        }
        s_funders = new address[](0);

        // Interactions
        _transferToOwner(balance);
    }

    /// @notice Gas-optimized withdrawal. Copies funders to memory once and resets storage with fewer SLOADs.
    /// @dev Reads `s_funders` into memory, so each storage slot of the array is read only once.
    function cheaperWithdraw() public onlyOwner nonReentrant {
        uint256 balance = address(this).balance;
        if (balance == 0) {
            revert FundMe__NoFunds();
        }

        // Effects
        address[] memory funders = s_funders;
        uint256 fundersLength = funders.length;
        for (uint256 i = 0; i < fundersLength; i++) {
            s_addressToAmountFunded[funders[i]] = 0;
        }
        delete s_funders;

        // Interactions
        _transferToOwner(balance);
    }

    /// @dev Sends `amount` wei to the owner and reverts on failure. Called only after state is cleared.
    /// @param amount The wei to transfer.
    function _transferToOwner(uint256 amount) private {
        (bool success,) = payable(i_owner).call{value: amount}("");
        if (!success) {
            revert FundMe__WithdrawFailed();
        }
        emit Withdrawn(i_owner, amount);
    }

    /// @notice Returns the amount of wei an address has funded since the last withdrawal.
    /// @param funder The address to query.
    function getAddressToAmountFunded(address funder) external view returns (uint256) {
        return s_addressToAmountFunded[funder];
    }

    /// @notice Returns the funder at a given index in the funders array.
    /// @param index Zero-based position in the funders array.
    function getFunder(uint256 index) external view returns (address) {
        return s_funders[index];
    }

    /// @notice Returns how many unique funders are currently recorded.
    function getFunderCount() external view returns (uint256) {
        return s_funders.length;
    }

    /// @notice Returns the owner address.
    function getOwner() external view returns (address) {
        return i_owner;
    }

    /// @notice Returns the version of the Chainlink price feed in use.
    function getVersion() external view returns (uint256) {
        return i_priceFeed.version();
    }

    /// @notice Returns the USD value (18 decimals) of a given amount of ETH in wei.
    /// @param ethAmount Amount of ETH in wei.
    function getConversionRate(uint256 ethAmount) external view returns (uint256) {
        return ethAmount.getConversionRate(i_priceFeed);
    }

    /// @notice Returns the minimum ETH amount (in wei) required to fund the contract.
    /// @dev Rounded up, so the returned value always satisfies `MINIMUM_USD`.
    function getEntranceFee() external view returns (uint256) {
        return PriceConverter.getEthAmountForUsd(MINIMUM_USD, i_priceFeed);
    }

    /// @notice Returns the ETH balance of the contract in wei.
    function getContractBalance() external view returns (uint256) {
        return address(this).balance;
    }
}
