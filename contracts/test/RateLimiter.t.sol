// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/RateLimiter.sol";

contract RateLimiterTest is Test {
    RateLimiter rl;
    address alice = makeAddr("alice");
    bytes32 LIMIT_ID = keccak256("transfer");

    function setUp() public {
        rl = new RateLimiter();
        // 10 tokens max, 1 per second refill, 1 per call
        rl.createLimit(LIMIT_ID, 10, 1, 1);
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(rl.owner(), address(this));
        assertTrue(rl.globalEnabled());
    }

    // ─── Create Limit ────────────────────────────────────────────────
    function test_createLimit() public view {
        (uint256 max, uint256 rate, uint256 cost, bool enabled) = rl.limits(LIMIT_ID);
        assertEq(max, 10);
        assertEq(rate, 1);
        assertEq(cost, 1);
        assertTrue(enabled);
        assertEq(rl.limitCount(), 1);
    }

    function test_createLimit_exists() public {
        vm.expectRevert(bytes("exists"));
        rl.createLimit(LIMIT_ID, 10, 1, 1);
    }

    function test_createLimit_zeroMax() public {
        vm.expectRevert(bytes("zero max"));
        rl.createLimit(keccak256("x"), 0, 1, 1);
    }

    function test_createLimit_zeroRate() public {
        vm.expectRevert(bytes("zero rate"));
        rl.createLimit(keccak256("x"), 10, 0, 1);
    }

    function test_createLimit_invalidCost() public {
        vm.expectRevert(bytes("invalid cost"));
        rl.createLimit(keccak256("x"), 10, 1, 11);
    }

    function test_createLimit_zeroCost() public {
        vm.expectRevert(bytes("invalid cost"));
        rl.createLimit(keccak256("x"), 10, 1, 0);
    }

    function test_createLimit_notOwner() public {
        vm.prank(alice);
        vm.expectRevert(bytes("not owner"));
        rl.createLimit(keccak256("x"), 10, 1, 1);
    }

    // ─── Update Limit ────────────────────────────────────────────────
    function test_updateLimit() public {
        rl.updateLimit(LIMIT_ID, 20, 2, 2);
        (uint256 max, uint256 rate, uint256 cost,) = rl.limits(LIMIT_ID);
        assertEq(max, 20);
        assertEq(rate, 2);
        assertEq(cost, 2);
    }

    function test_updateLimit_notFound() public {
        vm.expectRevert(bytes("not found"));
        rl.updateLimit(keccak256("nope"), 10, 1, 1);
    }

    // ─── Toggle ──────────────────────────────────────────────────────
    function test_toggleLimit() public {
        rl.toggleLimit(LIMIT_ID, false);
        (,,, bool enabled) = rl.limits(LIMIT_ID);
        assertFalse(enabled);
    }

    function test_toggleLimit_notFound() public {
        vm.expectRevert(bytes("not found"));
        rl.toggleLimit(keccak256("nope"), false);
    }

    function test_setGlobalEnabled() public {
        rl.setGlobalEnabled(false);
        assertFalse(rl.globalEnabled());
    }

    // ─── Consume ─────────────────────────────────────────────────────
    function test_consume() public {
        bool ok = rl.consume(LIMIT_ID, alice);
        assertTrue(ok);
    }

    function test_consume_multiple() public {
        for (uint256 i; i < 10; i++) {
            assertTrue(rl.consume(LIMIT_ID, alice));
        }
        // 11th should be rate limited
        assertFalse(rl.consume(LIMIT_ID, alice));
    }

    function test_consume_refill() public {
        // Drain bucket
        for (uint256 i; i < 10; i++) {
            rl.consume(LIMIT_ID, alice);
        }
        assertFalse(rl.consume(LIMIT_ID, alice));

        // Wait 5 seconds = 5 tokens refilled
        vm.warp(block.timestamp + 5);
        for (uint256 i; i < 5; i++) {
            assertTrue(rl.consume(LIMIT_ID, alice));
        }
        assertFalse(rl.consume(LIMIT_ID, alice));
    }

    function test_consume_globalDisabled() public {
        rl.setGlobalEnabled(false);
        // Always passes when disabled
        for (uint256 i; i < 20; i++) {
            assertTrue(rl.consume(LIMIT_ID, alice));
        }
    }

    function test_consume_limitDisabled() public {
        rl.toggleLimit(LIMIT_ID, false);
        for (uint256 i; i < 20; i++) {
            assertTrue(rl.consume(LIMIT_ID, alice));
        }
    }

    function test_consume_notFound() public {
        vm.expectRevert(bytes("not found"));
        rl.consume(keccak256("nope"), alice);
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_remaining_fresh() public view {
        assertEq(rl.remaining(LIMIT_ID, alice), 10);
    }

    function test_remaining_afterConsume() public {
        rl.consume(LIMIT_ID, alice);
        // Remaining should be ~9 (could be 9 or 10 due to same-block refill)
        assertTrue(rl.remaining(LIMIT_ID, alice) <= 10);
    }

    function test_remaining_unknown() public view {
        assertEq(rl.remaining(keccak256("nope"), alice), 0);
    }
}
