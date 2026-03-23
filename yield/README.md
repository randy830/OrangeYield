 `README.md`

#  OrangeYield

> Bitcoin-native yield aggregator built on the Stacks ecosystem — auto-compound your STX across top DeFi protocols.

### What is OrangeYield?

OrangeYield is a non-custodial yield aggregator on Stacks that automatically routes your STX across the best-yielding DeFi protocols (ALEX, Bitflow, and more) and compounds returns on your behalf. You deposit once, OrangeYield does the rest.

**Core principles:**
-  Non-custodial — your funds stay in the Clarity vault contract
-  Auto-compounding — harvested yield is reinvested, growing your share value
-  Modular strategies — new yield sources can be added without migrating funds
-  Share-based accounting — fair, transparent, manipulation-resistant

### How It Works
```
User Deposits STX
      │
      ▼
  OrangeYield Vault (orange-yield.clar)
      │
      ├──► Strategy 0: ALEX LP  (50% allocation)
      ├──► Strategy 1: Bitflow  (30% allocation)
      └──► Strategy 2: Reserve  (20% allocation)
               │
               ▼
         Harvest Yield
               │
          ─────┴──────
         │            │
      10% Fee      90% Compounded
      (Treasury)   (Back into Vault)
               │
               ▼
      Share Value Increases 
Public Functions
FunctionDescriptiondeposit(amount)Deposit STX, receive proportional shareswithdraw(shares)Burn shares, receive underlying STX + yieldharvest(yield)Owner: collect yield, auto-compound, take feeadd-strategy(...)Owner: register a new yield strategydeactivate-strategy(id)Owner: disable a strategyupdate-allocation(id, bps)Owner: rebalance strategy weightsclaim-fees()Owner: send accumulated fees to treasuryset-paused(bool)Owner: pause/unpause vaultset-treasury(principal)Owner: update fee recipient
Getting Started
bashgit clone https://github.com/randy830/OrangeYield.git
cd orangeyield
clarinet check
clarinet test
clarinet console
REPL Quick Start
clarity(contract-call? .orange-yield deposit u10000000)
(contract-call? .orange-yield get-user-balance tx-sender)
(contract-call? .orange-yield harvest u1000000)
(contract-call? .orange-yield withdraw u10000000)
```

### Fee Structure

| Fee Type | Rate | Recipient |
|---|---|---|
| Performance fee | 10% of harvested yield | Treasury |
| Deposit fee | None | — |
| Withdrawal fee | None | — |

### Roadmap
- [ ] ALEX LP strategy adapter
- [ ] Bitflow strategy adapter
- [ ] sBTC support
- [ ] Governance token ($OY)
- [ ] Frontend dApp (Next.js + Stacks.js)
- [ ] Third-party security audit