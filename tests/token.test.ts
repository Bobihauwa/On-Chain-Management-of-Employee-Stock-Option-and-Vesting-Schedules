import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const wallet1 = accounts.get("wallet_1")!;
const wallet2 = accounts.get("wallet_2")!;
const wallet3 = accounts.get("wallet_3")!;

describe("token contract - SIP-010 compliance", () => {
  
  describe("Token metadata functions", () => {
    it("returns correct token name", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-name",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.stringAscii("Equity Token"));
    });

    it("returns correct token symbol", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-symbol",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.stringAscii("EQT"));
    });

    it("returns correct decimals", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-decimals",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.uint(6));
    });

    it("returns token URI", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-token-uri",
        [],
        deployer
      );
      expect(result).toBeOk(
        Cl.some(Cl.stringUtf8("https://example.com/token-metadata.json"))
      );
    });
  });

  describe("Token supply and balances", () => {
    it("starts with zero total supply", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-total-supply",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.uint(0));
    });

    it("returns zero balance for new address", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeOk(Cl.uint(0));
    });

    it("checks sufficient balance returns false for zero balance", () => {
      const { result } = simnet.callReadOnlyFn(
        "token",
        "has-sufficient-balance",
        [Cl.principal(wallet1), Cl.uint(100)],
        deployer
      );
      expect(result).toBeBool(false);
    });
  });

  describe("Minting functionality", () => {
    it("allows contract owner to mint tokens", () => {
      const mintAmount = 1000000;
      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(mintAmount), Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify balance updated
      const { result: balanceResult } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(balanceResult).toBeOk(Cl.uint(mintAmount));

      // Verify total supply updated
      const { result: supplyResult } = simnet.callReadOnlyFn(
        "token",
        "get-total-supply",
        [],
        deployer
      );
      expect(supplyResult).toBeOk(Cl.uint(mintAmount));
    });

    it("prevents non-owner from minting tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(1000), Cl.principal(wallet2)],
        wallet1
      );
      expect(result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("prevents minting zero tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(0), Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeErr(Cl.uint(103)); // ERR_INVALID_AMOUNT
    });

    it("mints to multiple addresses correctly", () => {
      simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(500), Cl.principal(wallet1)],
        deployer
      );
      simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(300), Cl.principal(wallet2)],
        deployer
      );

      const { result: balance1 } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(balance1).toBeOk(Cl.uint(500));

      const { result: balance2 } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet2)],
        deployer
      );
      expect(balance2).toBeOk(Cl.uint(300));

      const { result: supply } = simnet.callReadOnlyFn(
        "token",
        "get-total-supply",
        [],
        deployer
      );
      expect(supply).toBeOk(Cl.uint(800));
    });
  });

  describe("Transfer functionality", () => {
    beforeEach(() => {
      // Mint tokens to wallet1 for transfer tests
      simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(1000), Cl.principal(wallet1)],
        deployer
      );
    });

    it("allows token holder to transfer tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "transfer",
        [
          Cl.uint(200),
          Cl.principal(wallet1),
          Cl.principal(wallet2),
          Cl.none(),
        ],
        wallet1
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify sender balance decreased
      const { result: senderBalance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(senderBalance).toBeOk(Cl.uint(800));

      // Verify recipient balance increased
      const { result: recipientBalance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet2)],
        deployer
      );
      expect(recipientBalance).toBeOk(Cl.uint(200));
    });

    it("prevents transfer from non-owner", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "transfer",
        [
          Cl.uint(100),
          Cl.principal(wallet1),
          Cl.principal(wallet3),
          Cl.none(),
        ],
        wallet2
      );
      expect(result).toBeErr(Cl.uint(101)); // ERR_NOT_TOKEN_OWNER
    });

    it("prevents transfer of zero amount", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "transfer",
        [
          Cl.uint(0),
          Cl.principal(wallet1),
          Cl.principal(wallet2),
          Cl.none(),
        ],
        wallet1
      );
      expect(result).toBeErr(Cl.uint(103)); // ERR_INVALID_AMOUNT
    });

    it("prevents transfer to self", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "transfer",
        [
          Cl.uint(100),
          Cl.principal(wallet1),
          Cl.principal(wallet1),
          Cl.none(),
        ],
        wallet1
      );
      expect(result).toBeErr(Cl.uint(104)); // ERR_INVALID_RECIPIENT
    });

    it("allows transfer with memo", () => {
      const memo = Cl.bufferFromUtf8("Test transfer");
      const { result } = simnet.callPublicFn(
        "token",
        "transfer",
        [
          Cl.uint(150),
          Cl.principal(wallet1),
          Cl.principal(wallet2),
          Cl.some(memo),
        ],
        wallet1
      );
      expect(result).toBeOk(Cl.bool(true));
    });
  });

  describe("Burning functionality", () => {
    beforeEach(() => {
      // Mint tokens for burn tests
      simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(1000), Cl.principal(wallet1)],
        deployer
      );
    });

    it("allows contract owner to burn tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "burn",
        [Cl.uint(300), Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify balance decreased
      const { result: balance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(balance).toBeOk(Cl.uint(700));

      // Verify total supply decreased
      const { result: supply } = simnet.callReadOnlyFn(
        "token",
        "get-total-supply",
        [],
        deployer
      );
      expect(supply).toBeOk(Cl.uint(700));
    });

    it("prevents non-owner from burning tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "burn",
        [Cl.uint(100), Cl.principal(wallet1)],
        wallet1
      );
      expect(result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("prevents burning zero tokens", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "burn",
        [Cl.uint(0), Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeErr(Cl.uint(103)); // ERR_INVALID_AMOUNT
    });
  });

  describe("Token URI management", () => {
    it("allows owner to update token URI", () => {
      const newUri = "https://newdomain.com/metadata.json";
      const { result } = simnet.callPublicFn(
        "token",
        "set-token-uri",
        [Cl.stringUtf8(newUri)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      // Verify URI updated
      const { result: uriResult } = simnet.callReadOnlyFn(
        "token",
        "get-token-uri",
        [],
        deployer
      );
      expect(uriResult).toBeOk(Cl.some(Cl.stringUtf8(newUri)));
    });

    it("prevents non-owner from updating token URI", () => {
      const { result } = simnet.callPublicFn(
        "token",
        "set-token-uri",
        [Cl.stringUtf8("https://malicious.com/metadata.json")],
        wallet1
      );
      expect(result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });
  });

  describe("Edge cases and security", () => {
    it("handles large token amounts correctly", () => {
      const largeAmount = 1000000000000; // 1 trillion micro-tokens
      const { result } = simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(largeAmount), Cl.principal(wallet1)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));

      const { result: balance } = simnet.callReadOnlyFn(
        "token",
        "get-balance",
        [Cl.principal(wallet1)],
        deployer
      );
      expect(balance).toBeOk(Cl.uint(largeAmount));
    });

    it("verifies has-sufficient-balance works correctly", () => {
      simnet.callPublicFn(
        "token",
        "mint",
        [Cl.uint(500), Cl.principal(wallet1)],
        deployer
      );

      const { result: sufficient } = simnet.callReadOnlyFn(
        "token",
        "has-sufficient-balance",
        [Cl.principal(wallet1), Cl.uint(300)],
        deployer
      );
      expect(sufficient).toBeBool(true);

      const { result: insufficient } = simnet.callReadOnlyFn(
        "token",
        "has-sufficient-balance",
        [Cl.principal(wallet1), Cl.uint(600)],
        deployer
      );
      expect(insufficient).toBeBool(false);
    });
  });
});
