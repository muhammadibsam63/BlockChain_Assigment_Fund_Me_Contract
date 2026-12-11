// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FundMe} from "../src/FundMe.sol";
import {PriceConverter} from "../src/PriceConverter.sol";
import {MockV3Aggregator} from "./mocks/MockV3Aggregator.sol";

/// @notice A contract that owns its own FundMe and refuses incoming ETH, so its withdrawal call fails.
contract RejectingOwner {
    FundMe public fundMe;

    constructor(address priceFeed) {
        fundMe = new FundMe(priceFeed); // msg.sender for FundMe is this contract, making it the owner
    }

    function withdraw() external {
        fundMe.withdraw();
    }

    receive() external payable {
        revert("ETH rejected");
    }
}

/// @notice Test suite for FundMe. Uses a local MockV3Aggregator, so no live network is needed.
contract FundMeTest is Test {
    FundMe internal fundMe;
    MockV3Aggregator internal mockPriceFeed;

    address internal owner = makeAddr("owner");
    address internal user = makeAddr("user");
    address internal user2 = makeAddr("user2");
    address internal user3 = makeAddr("user3");

    uint8 internal constant FEED_DECIMALS = 8;
    int256 internal constant INITIAL_PRICE = 2000e8; // $2,000.00
    uint256 internal constant SEND_VALUE = 0.1 ether; // worth $200 at the initial price
    uint256 internal constant STARTING_BALANCE = 10 ether;

    function setUp() public {
        vm.prank(owner);
        mockPriceFeed = new MockV3Aggregator(FEED_DECIMALS, INITIAL_PRICE);
        vm.prank(owner);
        fundMe = new FundMe(address(mockPriceFeed));

        vm.deal(user, STARTING_BALANCE);
        vm.deal(user2, STARTING_BALANCE);
        vm.deal(user3, STARTING_BALANCE);
    }

    // ---------------------------------------------------------------------
    // Deployment and getters
    // ---------------------------------------------------------------------

    function test_OwnerIsDeployer() public view {
        assertEq(fundMe.getOwner(), owner);
    }

    function test_MinimumUsdIsFiveDollars() public view {
        assertEq(fundMe.MINIMUM_USD(), 5e18);
    }

    function test_GetVersionReturnsFeedVersion() public view {
        assertEq(fundMe.getVersion(), mockPriceFeed.version());
    }

    function test_EntranceFeeMatchesMinimumUsd() public view {
        // $5 at $2,000/ETH is exactly 0.0025 ETH.
        assertEq(fundMe.getEntranceFee(), 0.0025 ether);
    }

    function test_EntranceFeeUpdatesWithPrice() public {
        // At $4,000/ETH, $5 is 0.00125 ETH.
        mockPriceFeed.updateAnswer(4000e8);
        assertEq(fundMe.getEntranceFee(), 0.00125 ether);
    }

    function test_EntranceFeeRoundsUp() public {
        // A price that does not divide evenly must round the fee up, never down.
        mockPriceFeed.updateAnswer(3e8); // $3 per ETH -> $5 needs 1.666... ETH
        uint256 fee = fundMe.getEntranceFee();
        uint256 usdValue = fundMe.getConversionRate(fee);
        assertGe(usdValue, fundMe.MINIMUM_USD());
    }

    // ---------------------------------------------------------------------
    // Price conversion
    // ---------------------------------------------------------------------

    function test_ConversionRateOneEtherIsTwoThousandDollars() public view {
        assertEq(fundMe.getConversionRate(1 ether), 2000e18);
    }

    function test_ConversionRateTenthOfEther() public view {
        assertEq(fundMe.getConversionRate(0.1 ether), 200e18);
    }

    function test_ConversionRateZeroIsZero() public view {
        assertEq(fundMe.getConversionRate(0), 0);
    }

    function test_ConversionRateHandlesDifferentFeedDecimals() public {
        // A feed with 18 decimals and the same $2,000 price must produce the same USD value.
        MockV3Aggregator feed18 = new MockV3Aggregator(18, 2000e18);
        FundMe fundMe18 = new FundMe(address(feed18));
        assertEq(fundMe18.getConversionRate(1 ether), 2000e18);
    }

    function test_RevertWhen_FeedDecimalsUnsupported() public {
        MockV3Aggregator badFeed = new MockV3Aggregator(19, 2000e19);
        FundMe badFundMe = new FundMe(address(badFeed));
        vm.expectRevert(abi.encodeWithSelector(PriceConverter.PriceConverter__UnsupportedDecimals.selector, uint8(19)));
        badFundMe.getConversionRate(1 ether);
    }

    function test_RevertWhen_PriceIsZero() public {
        mockPriceFeed.updateAnswer(0);
        vm.expectRevert(abi.encodeWithSelector(PriceConverter.PriceConverter__InvalidPrice.selector, int256(0)));
        fundMe.getConversionRate(1 ether);
    }

    function test_RevertWhen_PriceIsNegative() public {
        mockPriceFeed.updateAnswer(-1);
        vm.expectRevert(abi.encodeWithSelector(PriceConverter.PriceConverter__InvalidPrice.selector, int256(-1)));
        fundMe.getConversionRate(1 ether);
    }

    function test_RevertWhen_PriceIsStale() public {
        vm.warp(block.timestamp + 3 hours + 1);
        vm.prank(user);
        vm.expectRevert();
        fundMe.fund{value: SEND_VALUE}();
    }

    function test_PriceIsAcceptedAtStalenessBoundary() public {
        vm.warp(block.timestamp + 3 hours);
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        assertEq(fundMe.getAddressToAmountFunded(user), SEND_VALUE);
    }

    function test_RevertWhen_RoundIsIncomplete() public {
        // Simulate a feed whose answeredInRound lags behind roundId.
        IncompleteFeed incomplete = new IncompleteFeed();
        FundMe incompleteFundMe = new FundMe(address(incomplete));
        vm.expectRevert();
        incompleteFundMe.getConversionRate(1 ether);
    }

    // ---------------------------------------------------------------------
    // Funding
    // ---------------------------------------------------------------------

    function test_FundRevertsWhenBelowMinimum() public {
        uint256 tooLittle = 0.0024 ether; // $4.80
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(FundMe.FundMe__NotEnoughETH.selector, 4.8e18, 5e18));
        fundMe.fund{value: tooLittle}();
    }

    function test_FundSucceedsAtExactMinimum() public {
        vm.prank(user);
        fundMe.fund{value: 0.0025 ether}();
        assertEq(fundMe.getAddressToAmountFunded(user), 0.0025 ether);
    }

    function test_FundRevertsOnZeroValue() public {
        vm.prank(user);
        vm.expectRevert(FundMe.FundMe__ZeroValue.selector);
        fundMe.fund{value: 0}();
    }

    function test_FundUpdatesAddressMappingAndFunders() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        assertEq(fundMe.getAddressToAmountFunded(user), SEND_VALUE);
        assertEq(fundMe.getFunder(0), user);
        assertEq(fundMe.getFunderCount(), 1);
    }

    function test_FundUpdatesContractBalance() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        assertEq(address(fundMe).balance, SEND_VALUE);
        assertEq(fundMe.getContractBalance(), SEND_VALUE);
        assertEq(user.balance, STARTING_BALANCE - SEND_VALUE);
    }

    function test_FundEmitsFundedEvent() public {
        vm.expectEmit(true, false, false, true, address(fundMe));
        emit FundMe.Funded(user, SEND_VALUE);

        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
    }

    function test_ReceiveFunctionFunds() public {
        vm.prank(user);
        (bool success,) = address(fundMe).call{value: SEND_VALUE}("");
        assertTrue(success);
        assertEq(fundMe.getAddressToAmountFunded(user), SEND_VALUE);
    }

    function test_RepeatedFundingFromSameUserDoesNotDuplicateFunder() public {
        vm.startPrank(user);
        fundMe.fund{value: SEND_VALUE}();
        fundMe.fund{value: SEND_VALUE}();
        vm.stopPrank();

        assertEq(fundMe.getAddressToAmountFunded(user), 2 * SEND_VALUE);
        assertEq(fundMe.getFunderCount(), 1);
    }

    function test_MultipleFundersAreTrackedInOrder() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(user2);
        fundMe.fund{value: 0.5 ether}();
        vm.prank(user3);
        fundMe.fund{value: 0.01 ether}();

        assertEq(fundMe.getFunderCount(), 3);
        assertEq(fundMe.getFunder(0), user);
        assertEq(fundMe.getFunder(1), user2);
        assertEq(fundMe.getFunder(2), user3);
        assertEq(fundMe.getAddressToAmountFunded(user2), 0.5 ether);
        assertEq(address(fundMe).balance, SEND_VALUE + 0.5 ether + 0.01 ether);
    }

    function test_GetFunderRevertsOutOfBounds() public {
        vm.expectRevert();
        fundMe.getFunder(0);
    }

    function test_UnfundedAddressHasZeroBalance() public view {
        assertEq(fundMe.getAddressToAmountFunded(user), 0);
    }

    // ---------------------------------------------------------------------
    // Withdrawals: access control
    // ---------------------------------------------------------------------

    function test_WithdrawRevertsForNonOwner() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        vm.prank(user);
        vm.expectRevert(FundMe.FundMe__NotOwner.selector);
        fundMe.withdraw();
    }

    function test_CheaperWithdrawRevertsForNonOwner() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        vm.prank(user);
        vm.expectRevert(FundMe.FundMe__NotOwner.selector);
        fundMe.cheaperWithdraw();
    }

    // ---------------------------------------------------------------------
    // Withdrawals: success
    // ---------------------------------------------------------------------

    function test_WithdrawTransfersFullBalanceToOwner() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(user2);
        fundMe.fund{value: 0.5 ether}();

        uint256 ownerBefore = owner.balance;
        vm.prank(owner);
        fundMe.withdraw();

        assertEq(address(fundMe).balance, 0);
        assertEq(owner.balance, ownerBefore + SEND_VALUE + 0.5 ether);
    }

    function test_WithdrawResetsFunderMappingsAndArray() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(user2);
        fundMe.fund{value: SEND_VALUE}();

        vm.prank(owner);
        fundMe.withdraw();

        assertEq(fundMe.getAddressToAmountFunded(user), 0);
        assertEq(fundMe.getAddressToAmountFunded(user2), 0);
        assertEq(fundMe.getFunderCount(), 0);
    }

    function test_WithdrawEmitsWithdrawnEvent() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        vm.expectEmit(true, false, false, true, address(fundMe));
        emit FundMe.Withdrawn(owner, SEND_VALUE);

        vm.prank(owner);
        fundMe.withdraw();
    }

    function test_CheaperWithdrawTransfersFullBalanceToOwner() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(user2);
        fundMe.fund{value: 0.5 ether}();

        uint256 ownerBefore = owner.balance;
        vm.prank(owner);
        fundMe.cheaperWithdraw();

        assertEq(address(fundMe).balance, 0);
        assertEq(owner.balance, ownerBefore + SEND_VALUE + 0.5 ether);
    }

    function test_CheaperWithdrawResetsFunderMappingsAndArray() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(user2);
        fundMe.fund{value: SEND_VALUE}();

        vm.prank(owner);
        fundMe.cheaperWithdraw();

        assertEq(fundMe.getAddressToAmountFunded(user), 0);
        assertEq(fundMe.getAddressToAmountFunded(user2), 0);
        assertEq(fundMe.getFunderCount(), 0);
    }

    function test_CheaperWithdrawEmitsWithdrawnEvent() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        vm.expectEmit(true, false, false, true, address(fundMe));
        emit FundMe.Withdrawn(owner, SEND_VALUE);

        vm.prank(owner);
        fundMe.cheaperWithdraw();
    }

    // ---------------------------------------------------------------------
    // Withdrawals: failure cases
    // ---------------------------------------------------------------------

    function test_WithdrawRevertsWhenNoFunds() public {
        vm.prank(owner);
        vm.expectRevert(FundMe.FundMe__NoFunds.selector);
        fundMe.withdraw();
    }

    function test_CheaperWithdrawRevertsWhenNoFunds() public {
        vm.prank(owner);
        vm.expectRevert(FundMe.FundMe__NoFunds.selector);
        fundMe.cheaperWithdraw();
    }

    function test_WithdrawRevertsWhenOwnerRejectsEth() public {
        RejectingOwner rejectingOwner = new RejectingOwner(address(mockPriceFeed));
        FundMe ownedFundMe = rejectingOwner.fundMe();

        vm.prank(user);
        ownedFundMe.fund{value: SEND_VALUE}();

        vm.expectRevert(FundMe.FundMe__WithdrawFailed.selector);
        rejectingOwner.withdraw();

        // State is restored on revert, so the funds are still recorded.
        assertEq(address(ownedFundMe).balance, SEND_VALUE);
        assertEq(ownedFundMe.getAddressToAmountFunded(user), SEND_VALUE);
    }

    function test_WithdrawAllowsCleanStateAfterRevert() public {
        vm.prank(owner);
        vm.expectRevert(FundMe.FundMe__NoFunds.selector);
        fundMe.withdraw();

        // After a reverted withdrawal, normal funding and withdrawal still work.
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(owner);
        fundMe.withdraw();
        assertEq(address(fundMe).balance, 0);
    }

    // ---------------------------------------------------------------------
    // Repeated cycles and state consistency
    // ---------------------------------------------------------------------

    function test_RepeatedFundingAndWithdrawalsStayConsistent() public {
        for (uint256 cycle = 0; cycle < 3; cycle++) {
            vm.prank(user);
            fundMe.fund{value: SEND_VALUE}();
            vm.prank(user2);
            fundMe.fund{value: 0.01 ether}();

            assertEq(fundMe.getFunderCount(), 2);
            assertEq(fundMe.getAddressToAmountFunded(user), SEND_VALUE);

            vm.prank(owner);
            fundMe.cheaperWithdraw();

            assertEq(fundMe.getFunderCount(), 0);
            assertEq(fundMe.getAddressToAmountFunded(user), 0);
            assertEq(address(fundMe).balance, 0);
        }
    }

    function test_AlternatingWithdrawFunctionsBothWork() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(owner);
        fundMe.withdraw();

        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(owner);
        fundMe.cheaperWithdraw();

        assertEq(address(fundMe).balance, 0);
        assertEq(fundMe.getFunderCount(), 0);
    }

    function test_FundingAfterWithdrawalRecordsFunderAgain() public {
        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(owner);
        fundMe.withdraw();

        vm.prank(user);
        fundMe.fund{value: SEND_VALUE}();

        assertEq(fundMe.getFunderCount(), 1);
        assertEq(fundMe.getFunder(0), user);
    }

    // ---------------------------------------------------------------------
    // Fuzz tests
    // ---------------------------------------------------------------------

    function testFuzz_FundAcceptsAnyAmountAboveMinimum(uint256 amount) public {
        amount = bound(amount, fundMe.getEntranceFee(), 100 ether);
        vm.deal(user, amount);
        vm.prank(user);
        fundMe.fund{value: amount}();
        assertEq(fundMe.getAddressToAmountFunded(user), amount);
    }

    function testFuzz_FundRejectsAmountBelowMinimum(uint256 amount) public {
        uint256 minimum = fundMe.getEntranceFee();
        amount = bound(amount, 1, minimum - 1);
        vm.deal(user, amount);
        vm.prank(user);
        vm.expectRevert();
        fundMe.fund{value: amount}();
    }

    function testFuzz_ConversionIsLinear(uint96 weiAmount) public view {
        uint256 single = fundMe.getConversionRate(weiAmount);
        uint256 doubled = fundMe.getConversionRate(uint256(weiAmount) * 2);
        assertApproxEqAbs(doubled, single * 2, 1);
    }
}

/// @notice A feed whose answeredInRound is behind roundId, to test IncompleteRound handling.
contract IncompleteFeed {
    function decimals() external pure returns (uint8) {
        return 8;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (2, 2000e8, block.timestamp, block.timestamp, 1);
    }

    function version() external pure returns (uint256) {
        return 4;
    }
}
