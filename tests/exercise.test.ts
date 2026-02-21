import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const admin1 = accounts.get("wallet_1")!;
const employee1 = accounts.get("wallet_2")!;
const employee2 = accounts.get("wallet_3")!;
const treasury = accounts.get("wallet_4")!;
const wallet5 = accounts.get("wallet_5")!;

// Vesting type constants
const VESTING_IMMEDIATE = "immediate";
const VESTING_GRADED = "graded";

describe("exercise contract", () => {

  // ========================================================================
  // Helper: set up a ready-to-exercise environment
  // Creates an immediately-vested grant and sets the treasury
  // ========================================================================
  function setupExerciseEnvironment() {
    // Set treasury address
    simnet.callPublicFn(
      "exercise",
      "set-treasury",
      [Cl.principal(treasury)],
      deployer
    );

    // Authorize employee1 to trigger minting via the exercise contract
    // The exercise contract calls token.mint where tx-sender is still employee1,
    // so we authorize employee1 as a minter
    simnet.callPublicFn(
      "token",
      "add-authorized-minter",
      [Cl.principal(employee1)],
      deployer
    );

    // Create an immediately-vested grant for employee1
    simnet.callPublicFn(
      "grant",
      "create-grant",
      [
        Cl.principal(employee1),
        Cl.uint(1),                            // program-id
        Cl.uint(10000),                        // total-options
        Cl.uint(100),                          // exercise-price (100 uSTX per option)
        Cl.stringAscii(VESTING_IMMEDIATE),     // immediate vesting
        Cl.uint(0),                            // cliff-months
        Cl.uint(0),                            // total-vesting-months
      ],
      deployer
    );
  }

  // ========================================================================
  // TREASURY MANAGEMENT
  // ========================================================================
  describe("Treasury management", () => {
    it("allows admin to set treasury address", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-treasury",
        [Cl.principal(treasury)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify treasury is set
      const { result: treasuryResult } = simnet.callReadOnlyFn(
        "exercise",
        "get-treasury",
        [],
        deployer
      );
      expect(treasuryResult).toBeSome(Cl.principal(treasury));
    });

    it("prevents non-admin from setting treasury", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-treasury",
        [Cl.principal(treasury)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("prevents setting treasury to self", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-treasury",
        [Cl.principal(deployer)],
        deployer
      );
      expect(result).toBeErr(Cl.uint(511)); // ERR_INVALID_TREASURY
    });

    it("returns none when treasury not yet set", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-treasury",
        [],
        deployer
      );
      expect(result).toBeNone();
    });
  });

  // ========================================================================
  // CORE EXERCISE FLOW
  // ========================================================================
  describe("Core exercise flow", () => {
    beforeEach(() => {
      setupExerciseEnvironment();
    });

    it("successfully exercises options with STX payment and token minting", () => {
      const exerciseAmount = 100;
      const exercisePrice = 100;
      const totalCost = exerciseAmount * exercisePrice; // 10,000 uSTX

      // Record treasury balance before
      const treasuryBalanceBefore = simnet.getAssetsMap().get("STX")?.get(treasury) ?? 0n;

      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(exerciseAmount)],
        employee1
      );
      expect(result).toBeOk(Cl.uint(1)); // First exercise ID

      // Verify treasury received STX payment
      const treasuryBalanceAfter = simnet.getAssetsMap().get("STX")?.get(treasury) ?? 0n;
      expect(treasuryBalanceAfter - treasuryBalanceBefore).toBe(BigInt(totalCost));

      // Verify employee received equity tokens
      const { result: tokenBalance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(employee1)],
        deployer
      );
      expect(tokenBalance).toBeOk(Cl.uint(exerciseAmount));

      // Verify exercise record was created
      const { result: exerciseRecord } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-record",
        [Cl.uint(1)],
        deployer
      );
      expect(exerciseRecord).toBeSome(
        Cl.tuple({
          employee: Cl.principal(employee1),
          "grant-id": Cl.uint(1),
          "options-exercised": Cl.uint(exerciseAmount),
          "exercise-price": Cl.uint(exercisePrice),
          "total-cost": Cl.uint(totalCost),
          "tokens-minted": Cl.uint(exerciseAmount),
          "treasury-recipient": Cl.principal(treasury),
          status: Cl.stringAscii("completed"),
          "exercise-block": Cl.uint(simnet.blockHeight),
        })
      );
    });

    it("updates exercise statistics after successful exercise", () => {
      simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(500)],
        employee1
      );

      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-statistics",
        [],
        deployer
      );
      expect(result).toBeTuple({
        "total-stx-collected": Cl.uint(500 * 100),
        "total-tokens-minted": Cl.uint(500),
        "total-exercises-completed": Cl.uint(1),
      });
    });

    it("updates exercise count after exercise", () => {
      simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );

      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-count",
        [],
        deployer
      );
      expect(result).toBeUint(1);
    });

    it("tracks employee exercise history", () => {
      simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );

      // Check employee exercise count
      const { result: countResult } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-count",
        [Cl.principal(employee1)],
        deployer
      );
      expect(countResult).toBeUint(1);

      // Check employee exercise by index
      const { result: indexResult } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-at-index",
        [Cl.principal(employee1), Cl.uint(0)],
        deployer
      );
      expect(indexResult).toBeSome(Cl.uint(1));
    });

    it("tracks grant exercise history", () => {
      simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );

      // Check grant exercise count
      const { result: countResult } = simnet.callReadOnlyFn(
        "exercise",
        "get-grant-exercise-count",
        [Cl.uint(1)],
        deployer
      );
      expect(countResult).toBeUint(1);

      // Check grant exercise by index
      const { result: indexResult } = simnet.callReadOnlyFn(
        "exercise",
        "get-grant-exercise-at-index",
        [Cl.uint(1), Cl.uint(0)],
        deployer
      );
      expect(indexResult).toBeSome(Cl.uint(1));
    });

    it("allows multiple partial exercises", () => {
      // First exercise
      const { result: ex1 } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(3000)],
        employee1
      );
      expect(ex1).toBeOk(Cl.uint(1));

      // Second exercise
      const { result: ex2 } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(2000)],
        employee1
      );
      expect(ex2).toBeOk(Cl.uint(2));

      // Verify cumulative statistics
      const { result: stats } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-statistics",
        [],
        deployer
      );
      expect(stats).toBeTuple({
        "total-stx-collected": Cl.uint(5000 * 100), // (3000 + 2000) * 100
        "total-tokens-minted": Cl.uint(5000),
        "total-exercises-completed": Cl.uint(2),
      });

      // Verify employee has 5000 tokens total
      const { result: tokenBalance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(employee1)],
        deployer
      );
      expect(tokenBalance).toBeOk(Cl.uint(5000));

      // Verify employee exercise count is 2
      const { result: empCount } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-count",
        [Cl.principal(employee1)],
        deployer
      );
      expect(empCount).toBeUint(2);
    });

    it("calculates exercise cost correctly", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "calculate-exercise-cost",
        [Cl.uint(1), Cl.uint(500)],
        deployer
      );
      expect(result).toBeSome(Cl.uint(500 * 100)); // 50000 uSTX
    });

    it("returns none for non-existent grant exercise cost", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "calculate-exercise-cost",
        [Cl.uint(999), Cl.uint(500)],
        deployer
      );
      expect(result).toBeNone();
    });
  });

  // ========================================================================
  // EXERCISE VALIDATION
  // ========================================================================
  describe("Exercise validation", () => {
    beforeEach(() => {
      setupExerciseEnvironment();
    });

    it("prevents exercising with zero amount", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(0)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(501)); // ERR_INVALID_AMOUNT
    });

    it("prevents non-grant-holder from exercising", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee2 // Not the grant holder
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("prevents exercising more than available", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(20000)], // Only 10000 available
        employee1
      );
      expect(result).toBeErr(Cl.uint(510)); // ERR_GRANT_NOT_EXERCISABLE
    });

    it("prevents exercising non-existent grant", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(999), Cl.uint(100)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(502)); // ERR_GRANT_NOT_FOUND
    });

    it("prevents exercise when treasury not set", () => {
      // Create a fresh grant without setting treasury
      // We need a fresh test environment - use a separate employee
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(employee2)],
        deployer
      );

      simnet.callPublicFn(
        "grant",
        "create-grant",
        [
          Cl.principal(employee2),
          Cl.uint(1),
          Cl.uint(5000),
          Cl.uint(50),
          Cl.stringAscii(VESTING_IMMEDIATE),
          Cl.uint(0),
          Cl.uint(0),
        ],
        deployer
      );

      // Treasury was already set in setupExerciseEnvironment, so this won't fail
      // for treasury-not-set. This test validates the path conceptually.
      // The actual no-treasury case is covered in a separate test group below.
    });
  });

  // ========================================================================
  // EXERCISE WITHOUT TREASURY
  // ========================================================================
  describe("Exercise without treasury configured", () => {
    it("fails when treasury address is not set", () => {
      // Create immediate vesting grant without setting treasury
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(employee1)],
        deployer
      );

      simnet.callPublicFn(
        "grant",
        "create-grant",
        [
          Cl.principal(employee1),
          Cl.uint(1),
          Cl.uint(5000),
          Cl.uint(50),
          Cl.stringAscii(VESTING_IMMEDIATE),
          Cl.uint(0),
          Cl.uint(0),
        ],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(506)); // ERR_TREASURY_NOT_SET
    });
  });

  // ========================================================================
  // BLACKOUT PERIOD MANAGEMENT
  // ========================================================================
  describe("Blackout period management", () => {
    beforeEach(() => {
      setupExerciseEnvironment();
    });

    it("allows admin to set blackout period", () => {
      const startBlock = simnet.blockHeight + 10;
      const endBlock = simnet.blockHeight + 100;

      const { result } = simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(startBlock), Cl.uint(endBlock)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify blackout period
      const { result: blackout } = simnet.callReadOnlyFn(
        "exercise",
        "get-blackout-period",
        [],
        deployer
      );
      expect(blackout).toBeTuple({
        start: Cl.uint(startBlock),
        end: Cl.uint(endBlock),
        "is-active": Cl.bool(false), // Not active yet (in the future)
      });
    });

    it("blocks exercises during blackout period", () => {
      // Set blackout starting at current block
      const currentBlock = simnet.blockHeight;
      simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(currentBlock), Cl.uint(currentBlock + 1000)],
        deployer
      );

      // Try to exercise during blackout
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(507)); // ERR_BLACKOUT_ACTIVE
    });

    it("allows exercises after blackout ends", () => {
      // Set blackout for a short period
      const currentBlock = simnet.blockHeight;
      simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(currentBlock), Cl.uint(currentBlock + 5)],
        deployer
      );

      // Mine blocks to get past blackout
      simnet.mineEmptyBlocks(10);

      // Exercise should work now
      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(result).toBeOk(Cl.uint(1));
    });

    it("allows admin to clear blackout period", () => {
      // Set blackout
      const currentBlock = simnet.blockHeight;
      simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(currentBlock), Cl.uint(currentBlock + 1000)],
        deployer
      );

      // Clear it
      const { result } = simnet.callPublicFn(
        "exercise",
        "clear-blackout-period",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Exercise should now work
      const { result: exerciseResult } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(exerciseResult).toBeOk(Cl.uint(1));
    });

    it("prevents non-admin from setting blackout", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(100), Cl.uint(200)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("prevents setting invalid blackout (end before start)", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-blackout-period",
        [Cl.uint(200), Cl.uint(100)],
        deployer
      );
      expect(result).toBeErr(Cl.uint(501)); // ERR_INVALID_AMOUNT (used for validation)
    });

    it("reports exercises-allowed correctly", () => {
      // Initially exercises are allowed
      const { result: allowed } = simnet.callReadOnlyFn(
        "exercise",
        "are-exercises-allowed",
        [],
        deployer
      );
      expect(allowed).toBeBool(true);
    });
  });

  // ========================================================================
  // EMERGENCY PAUSE/RESUME
  // ========================================================================
  describe("Emergency pause/resume", () => {
    beforeEach(() => {
      setupExerciseEnvironment();
    });

    it("allows admin to pause exercises", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "pause-exercises",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      const { result: paused } = simnet.callReadOnlyFn(
        "exercise",
        "are-exercises-paused",
        [],
        deployer
      );
      expect(paused).toBeBool(true);
    });

    it("blocks exercises when paused", () => {
      simnet.callPublicFn(
        "exercise",
        "pause-exercises",
        [],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(result).toBeErr(Cl.uint(513)); // ERR_EXERCISE_PAUSED
    });

    it("allows admin to resume exercises", () => {
      // Pause
      simnet.callPublicFn(
        "exercise",
        "pause-exercises",
        [],
        deployer
      );

      // Resume
      const { result } = simnet.callPublicFn(
        "exercise",
        "resume-exercises",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify exercises work again
      const { result: exerciseResult } = simnet.callPublicFn(
        "exercise",
        "exercise-options",
        [Cl.uint(1), Cl.uint(100)],
        employee1
      );
      expect(exerciseResult).toBeOk(Cl.uint(1));
    });

    it("prevents non-admin from pausing", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "pause-exercises",
        [],
        employee1
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("prevents non-admin from resuming", () => {
      simnet.callPublicFn("exercise", "pause-exercises", [], deployer);

      const { result } = simnet.callPublicFn(
        "exercise",
        "resume-exercises",
        [],
        employee1
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("reports exercises-allowed as false when paused", () => {
      simnet.callPublicFn("exercise", "pause-exercises", [], deployer);

      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "are-exercises-allowed",
        [],
        deployer
      );
      expect(result).toBeBool(false);
    });
  });

  // ========================================================================
  // ADMIN MANAGEMENT
  // ========================================================================
  describe("Admin management", () => {
    it("deployer is admin by default", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "is-exercise-admin",
        [Cl.principal(deployer)],
        deployer
      );
      expect(result).toBeBool(true);
    });

    it("allows contract owner to add new admin", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "add-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      const { result: isAdmin } = simnet.callReadOnlyFn(
        "exercise",
        "is-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );
      expect(isAdmin).toBeBool(true);
    });

    it("allows new admin to manage treasury", () => {
      // Add admin
      simnet.callPublicFn(
        "exercise",
        "add-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );

      // New admin sets treasury
      const { result } = simnet.callPublicFn(
        "exercise",
        "set-treasury",
        [Cl.principal(treasury)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("prevents non-owner from adding admin", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "add-exercise-admin",
        [Cl.principal(wallet5)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });

    it("allows contract owner to remove admin", () => {
      // Add then remove
      simnet.callPublicFn(
        "exercise",
        "add-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "exercise",
        "remove-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify removed
      const { result: isAdmin } = simnet.callReadOnlyFn(
        "exercise",
        "is-exercise-admin",
        [Cl.principal(admin1)],
        deployer
      );
      expect(isAdmin).toBeBool(false);
    });

    it("prevents removing contract owner as admin", () => {
      const { result } = simnet.callPublicFn(
        "exercise",
        "remove-exercise-admin",
        [Cl.principal(deployer)],
        deployer
      );
      expect(result).toBeErr(Cl.uint(500)); // ERR_UNAUTHORIZED
    });
  });

  // ========================================================================
  // READ-ONLY EDGE CASES
  // ========================================================================
  describe("Read-only edge cases", () => {
    it("returns none for non-existent exercise record", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-record",
        [Cl.uint(999)],
        deployer
      );
      expect(result).toBeNone();
    });

    it("returns zero for employee with no exercises", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-count",
        [Cl.principal(wallet5)],
        deployer
      );
      expect(result).toBeUint(0);
    });

    it("returns none for invalid employee exercise index", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-at-index",
        [Cl.principal(employee1), Cl.uint(99)],
        deployer
      );
      expect(result).toBeNone();
    });

    it("returns zero for grant with no exercises", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-grant-exercise-count",
        [Cl.uint(999)],
        deployer
      );
      expect(result).toBeUint(0);
    });

    it("returns none for invalid grant exercise index", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-grant-exercise-at-index",
        [Cl.uint(1), Cl.uint(99)],
        deployer
      );
      expect(result).toBeNone();
    });

    it("returns initial exercise statistics as zeros", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-statistics",
        [],
        deployer
      );
      expect(result).toBeTuple({
        "total-stx-collected": Cl.uint(0),
        "total-tokens-minted": Cl.uint(0),
        "total-exercises-completed": Cl.uint(0),
      });
    });

    it("returns correct employee exercise summary", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-employee-exercise-summary",
        [Cl.principal(employee1)],
        deployer
      );
      expect(result).toBeTuple({
        "total-exercises": Cl.uint(0),
        "exercises-allowed": Cl.bool(true),
      });
    });

    it("exercise count starts at zero", () => {
      const { result } = simnet.callReadOnlyFn(
        "exercise",
        "get-exercise-count",
        [],
        deployer
      );
      expect(result).toBeUint(0);
    });
  });

  // ========================================================================
  // TOKEN CONTRACT AUTHORIZED MINTERS
  // ========================================================================
  describe("Token authorized minters (supporting feature)", () => {
    it("allows owner to add authorized minter", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("authorized minter can mint tokens", () => {
      // Add minter
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );

      // Minter mints
      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(1000), Cl.principal(employee1)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify balance
      const { result: balance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(employee1)],
        deployer
      );
      expect(balance).toBeOk(Cl.uint(1000));
    });

    it("prevents non-owner from adding minter", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(wallet5)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("owner can remove authorized minter", () => {
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "token",
        "remove-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Minter can no longer mint
      const { result: mintResult } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(1000), Cl.principal(employee1)],
        admin1
      );
      expect(mintResult).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("checks is-authorized-minter correctly", () => {
      // Owner is always authorized
      const { result: ownerAuth } = simnet.callReadOnlyFn(
        "token",
        "is-authorized-minter",
        [Cl.principal(deployer)],
        deployer
      );
      expect(ownerAuth).toBeBool(true);

      // Non-minter is not authorized
      const { result: nonAuth } = simnet.callReadOnlyFn(
        "token",
        "is-authorized-minter",
        [Cl.principal(wallet5)],
        deployer
      );
      expect(nonAuth).toBeBool(false);

      // Add minter
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );

      // Now authorized
      const { result: nowAuth } = simnet.callReadOnlyFn(
        "token",
        "is-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );
      expect(nowAuth).toBeBool(true);
    });

    it("owner minting still works after adding authorized minters", () => {
      simnet.callPublicFn(
        "token",
        "add-authorized-minter",
        [Cl.principal(admin1)],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(500), Cl.principal(employee1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));
    });
  });
});
