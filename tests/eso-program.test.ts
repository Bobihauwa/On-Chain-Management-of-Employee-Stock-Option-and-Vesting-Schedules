import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const admin1 = accounts.get("wallet_1")!;
const admin2 = accounts.get("wallet_2")!;
const wallet3 = accounts.get("wallet_3")!;

describe("eso-program contract", () => {
  
  describe("Program creation", () => {
    it("successfully creates a new ESO program", () => {
      const programName = "2024 Stock Option Plan";
      const totalShares = 1000000;
      const exercisePrice = 100;

      const { result } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [
          Cl.stringAscii(programName),
          Cl.uint(totalShares),
          Cl.uint(exercisePrice),
        ],
        admin1
      );
      expect(result).toBeOk(Cl.uint(1)); // First program ID

      // Verify program count incremented
      const { result: countResult } = simnet.callReadOnlyFn(
        "eso-program",
        "get-program-count",
        [],
        admin1
      );
      expect(countResult).toBeUint(1);
    });

    it("creates program with correct initial state", () => {
      const programName = "Initial Program";
      const totalShares = 500000;
      const exercisePrice = 50;

      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [
          Cl.stringAscii(programName),
          Cl.uint(totalShares),
          Cl.uint(exercisePrice),
        ],
        admin1
      );

      // Verify program details
      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "get-program",
        [Cl.uint(1)],
        admin1
      );

      expect(result).toBeSome(
        Cl.tuple({
          name: Cl.stringAscii(programName),
          admin: Cl.principal(admin1),
          "total-shares": Cl.uint(totalShares),
          "allocated-shares": Cl.uint(0),
          "available-shares": Cl.uint(totalShares),
          "exercise-price": Cl.uint(exercisePrice),
          "creation-date": Cl.uint(simnet.blockHeight),
          status: Cl.stringAscii("active"),
          "last-modified": Cl.uint(simnet.blockHeight),
        })
      );
    });

    it("prevents creating program with empty name", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii(""), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(207)); // ERR_INVALID_NAME
    });

    it("prevents creating program with zero shares", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test Program"), Cl.uint(0), Cl.uint(50)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(208)); // ERR_INVALID_SHARES
    });

    it("prevents creating program with zero exercise price", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test Program"), Cl.uint(100000), Cl.uint(0)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(209)); // ERR_INVALID_PRICE
    });

    it("creates multiple programs with sequential IDs", () => {
      const { result: program1 } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Program 1"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
      expect(program1).toBeOk(Cl.uint(1));

      const { result: program2 } = simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Program 2"), Cl.uint(200000), Cl.uint(75)],
        admin2
      );
      expect(program2).toBeOk(Cl.uint(2));

      // Verify count
      const { result: count } = simnet.callReadOnlyFn(
        "eso-program",
        "get-program-count",
        [],
        admin1
      );
      expect(count).toBeUint(2);
    });
  });

  describe("Program admin management", () => {
    beforeEach(() => {
      // Create a program for admin tests
      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test Program"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
    });

    it("sets creator as admin automatically", () => {
      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-admin",
        [Cl.uint(1), Cl.principal(admin1)],
        admin1
      );
      expect(result).toBeBool(true);
    });

    it("allows admin to add new admin", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "add-program-admin",
        [Cl.uint(1), Cl.principal(admin2)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify new admin added
      const { result: isAdmin } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-admin",
        [Cl.uint(1), Cl.principal(admin2)],
        admin1
      );
      expect(isAdmin).toBeBool(true);
    });

    it("prevents non-admin from adding admin", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "add-program-admin",
        [Cl.uint(1), Cl.principal(wallet3)],
        admin2
      );
      expect(result).toBeErr(Cl.uint(200)); // ERR_UNAUTHORIZED
    });

    it("allows admin to remove added admin", () => {
      // First add admin2
      simnet.callPublicFn(
        "eso-program",
        "add-program-admin",
        [Cl.uint(1), Cl.principal(admin2)],
        admin1
      );

      // Then remove
      const { result } = simnet.callPublicFn(
        "eso-program",
        "remove-program-admin",
        [Cl.uint(1), Cl.principal(admin2)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify removed
      const { result: isAdmin } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-admin",
        [Cl.uint(1), Cl.principal(admin2)],
        admin1
      );
      expect(isAdmin).toBeBool(false);
    });

    it("prevents removing original program admin", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "remove-program-admin",
        [Cl.uint(1), Cl.principal(admin1)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(200)); // ERR_UNAUTHORIZED
    });
  });

  describe("Program updates", () => {
    beforeEach(() => {
      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Original Name"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
    });

    it("allows admin to update program name", () => {
      const newName = "Updated Program Name";
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.some(Cl.stringAscii(newName)),
          Cl.none(),
          Cl.none(),
        ],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify program still exists (update was successful)
      const { result: program } = simnet.callReadOnlyFn(
        "eso-program",
        "get-program",
        [Cl.uint(1)],
        admin1
      );
      expect(program).not.toBeNone();
    });

    it("allows admin to update total shares", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.none(),
          Cl.some(Cl.uint(200000)),
          Cl.none(),
        ],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify available shares updated
      const { result: available } = simnet.callReadOnlyFn(
        "eso-program",
        "get-available-shares",
        [Cl.uint(1)],
        admin1
      );
      expect(available).toBeSome(Cl.uint(200000));
    });

    it("allows admin to update exercise price", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.none(),
          Cl.none(),
          Cl.some(Cl.uint(100)),
        ],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify price updated
      const { result: price } = simnet.callReadOnlyFn(
        "eso-program",
        "get-exercise-price",
        [Cl.uint(1)],
        admin1
      );
      expect(price).toBeSome(Cl.uint(100));
    });

    it("prevents non-admin from updating program", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.some(Cl.stringAscii("Malicious Update")),
          Cl.none(),
          Cl.none(),
        ],
        wallet3
      );
      expect(result).toBeErr(Cl.uint(200)); // ERR_UNAUTHORIZED
    });

    it("prevents reducing total shares below allocated", () => {
      // Allocate some shares first
      simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(50000)],
        admin1
      );

      // Try to reduce total shares below allocated
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.none(),
          Cl.some(Cl.uint(40000)),
          Cl.none(),
        ],
        admin1
      );
      expect(result).toBeErr(Cl.uint(204)); // ERR_INSUFFICIENT_SHARES
    });
  });

  describe("Share allocation and deallocation", () => {
    beforeEach(() => {
      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test Program"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
    });

    it("successfully allocates shares", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(30000)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify allocation
      const { result: allocated } = simnet.callReadOnlyFn(
        "eso-program",
        "get-allocated-shares",
        [Cl.uint(1)],
        admin1
      );
      expect(allocated).toBeSome(Cl.uint(30000));

      // Verify available decreased
      const { result: available } = simnet.callReadOnlyFn(
        "eso-program",
        "get-available-shares",
        [Cl.uint(1)],
        admin1
      );
      expect(available).toBeSome(Cl.uint(70000));
    });

    it("prevents allocation exceeding available shares", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(150000)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(204)); // ERR_INSUFFICIENT_SHARES
    });

    it("successfully deallocates shares", () => {
      // First allocate
      simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(40000)],
        admin1
      );

      // Then deallocate
      const { result } = simnet.callPublicFn(
        "eso-program",
        "deallocate-shares",
        [Cl.uint(1), Cl.uint(10000)],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify deallocation
      const { result: allocated } = simnet.callReadOnlyFn(
        "eso-program",
        "get-allocated-shares",
        [Cl.uint(1)],
        admin1
      );
      expect(allocated).toBeSome(Cl.uint(30000));

      // Verify available increased
      const { result: available } = simnet.callReadOnlyFn(
        "eso-program",
        "get-available-shares",
        [Cl.uint(1)],
        admin1
      );
      expect(available).toBeSome(Cl.uint(70000));
    });

    it("prevents deallocating more than allocated", () => {
      simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(20000)],
        admin1
      );

      const { result } = simnet.callPublicFn(
        "eso-program",
        "deallocate-shares",
        [Cl.uint(1), Cl.uint(30000)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(203)); // ERR_INVALID_PARAMETERS
    });
  });

  describe("Program status management", () => {
    beforeEach(() => {
      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test Program"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );
    });

    it("program starts as active", () => {
      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-active",
        [Cl.uint(1)],
        admin1
      );
      expect(result).toBeBool(true);
    });

    it("allows admin to change program status", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "set-program-status",
        [Cl.uint(1), Cl.stringAscii("inactive")],
        admin1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify status changed
      const { result: isActive } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-active",
        [Cl.uint(1)],
        admin1
      );
      expect(isActive).toBeBool(false);
    });

    it("prevents non-admin from changing status", () => {
      const { result } = simnet.callPublicFn(
        "eso-program",
        "set-program-status",
        [Cl.uint(1), Cl.stringAscii("closed")],
        wallet3
      );
      expect(result).toBeErr(Cl.uint(200)); // ERR_UNAUTHORIZED
    });

    it("prevents allocation to inactive program", () => {
      // Set program inactive
      simnet.callPublicFn(
        "eso-program",
        "set-program-status",
        [Cl.uint(1), Cl.stringAscii("inactive")],
        admin1
      );

      // Try to allocate shares
      const { result } = simnet.callPublicFn(
        "eso-program",
        "allocate-shares",
        [Cl.uint(1), Cl.uint(10000)],
        admin1
      );
      expect(result).toBeErr(Cl.uint(205)); // ERR_PROGRAM_INACTIVE
    });

    it("prevents updating inactive program", () => {
      // Set program inactive
      simnet.callPublicFn(
        "eso-program",
        "set-program-status",
        [Cl.uint(1), Cl.stringAscii("inactive")],
        admin1
      );

      // Try to update
      const { result } = simnet.callPublicFn(
        "eso-program",
        "update-program",
        [
          Cl.uint(1),
          Cl.some(Cl.stringAscii("New Name")),
          Cl.none(),
          Cl.none(),
        ],
        admin1
      );
      expect(result).toBeErr(Cl.uint(205)); // ERR_PROGRAM_INACTIVE
    });
  });

  describe("Read-only functions", () => {
    it("returns none for non-existent program", () => {
      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "get-program",
        [Cl.uint(999)],
        admin1
      );
      expect(result).toBeNone();
    });

    it("returns false for non-admin", () => {
      simnet.callPublicFn(
        "eso-program",
        "create-program",
        [Cl.stringAscii("Test"), Cl.uint(100000), Cl.uint(50)],
        admin1
      );

      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "is-program-admin",
        [Cl.uint(1), Cl.principal(wallet3)],
        admin1
      );
      expect(result).toBeBool(false);
    });

    it("returns none for shares queries on non-existent program", () => {
      const { result } = simnet.callReadOnlyFn(
        "eso-program",
        "get-available-shares",
        [Cl.uint(999)],
        admin1
      );
      expect(result).toBeNone();
    });
  });
});
