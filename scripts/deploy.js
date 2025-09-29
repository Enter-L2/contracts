const { ethers, upgrades } = require("hardhat");

async function main() {
  const [deployer] = await ethers.getSigners();
  
  console.log("Deploying contracts with the account:", deployer.address);
  console.log("Account balance:", (await deployer.getBalance()).toString());

  // Deploy mock tokens for testing (USDC/USDT)
  const MockERC20 = await ethers.getContractFactory("MockERC20");
  const usdc = await MockERC20.deploy("USD Coin", "USDC", 6);
  await usdc.deployed();
  console.log("USDC deployed to:", usdc.address);

  const usdt = await MockERC20.deploy("Tether USD", "USDT", 6);
  await usdt.deployed();
  console.log("USDT deployed to:", usdt.address);

  // Deploy governance token
  const governanceToken = await MockERC20.deploy("Enter L2 Token", "ENTER", 18);
  await governanceToken.deployed();
  console.log("Governance Token deployed to:", governanceToken.address);

  // Deploy Verifier (mock for now)
  const MockVerifier = await ethers.getContractFactory("MockVerifier");
  const verifier = await MockVerifier.deploy();
  await verifier.deployed();
  console.log("Verifier deployed to:", verifier.address);

  // Deploy StateManager
  const StateManager = await ethers.getContractFactory("StateManager");
  const genesisStateRoot = ethers.utils.keccak256(ethers.utils.toUtf8Bytes("genesis"));
  const stateManager = await upgrades.deployProxy(
    StateManager,
    [verifier.address, genesisStateRoot],
    { initializer: "initialize" }
  );
  await stateManager.deployed();
  console.log("StateManager deployed to:", stateManager.address);

  // Deploy Bridge
  const Bridge = await ethers.getContractFactory("Bridge");
  const bridge = await upgrades.deployProxy(
    Bridge,
    [verifier.address],
    { initializer: "initialize" }
  );
  await bridge.deployed();
  console.log("Bridge deployed to:", bridge.address);

  // Add supported tokens to bridge
  await bridge.addSupportedToken(usdc.address);
  await bridge.addSupportedToken(usdt.address);
  console.log("Added USDC and USDT as supported tokens");

  // Deploy wallet implementations
  const ConsumerWallet = await ethers.getContractFactory("ConsumerWallet");
  const consumerWalletImpl = await ConsumerWallet.deploy();
  await consumerWalletImpl.deployed();
  console.log("ConsumerWallet implementation deployed to:", consumerWalletImpl.address);

  const MerchantWallet = await ethers.getContractFactory("MerchantWallet");
  const merchantWalletImpl = await MerchantWallet.deploy();
  await merchantWalletImpl.deployed();
  console.log("MerchantWallet implementation deployed to:", merchantWalletImpl.address);

  // Deploy WalletFactory
  const WalletFactory = await ethers.getContractFactory("WalletFactory");
  const walletFactory = await upgrades.deployProxy(
    WalletFactory,
    [consumerWalletImpl.address, merchantWalletImpl.address],
    { initializer: "initialize" }
  );
  await walletFactory.deployed();
  console.log("WalletFactory deployed to:", walletFactory.address);

  // Deploy NameRegistry
  const NameRegistry = await ethers.getContractFactory("NameRegistry");
  const nameRegistry = await upgrades.deployProxy(
    NameRegistry,
    [
      ethers.utils.parseEther("0.01"), // 0.01 ETH registration fee
      ethers.utils.parseEther("0.005"), // 0.005 ETH renewal fee
      365 * 24 * 60 * 60, // 1 year registration period
      30 * 24 * 60 * 60   // 30 days grace period
    ],
    { initializer: "initialize" }
  );
  await nameRegistry.deployed();
  console.log("NameRegistry deployed to:", nameRegistry.address);

  // Deploy PhoneResolver
  const PhoneResolver = await ethers.getContractFactory("PhoneResolver");
  const phoneResolver = await upgrades.deployProxy(
    PhoneResolver,
    [
      ethers.utils.parseEther("0.001"), // 0.001 ETH verification fee
      24 * 60 * 60 // 24 hours verification expiry
    ],
    { initializer: "initialize" }
  );
  await phoneResolver.deployed();
  console.log("PhoneResolver deployed to:", phoneResolver.address);

  // Deploy StakingPool
  const StakingPool = await ethers.getContractFactory("StakingPool");
  const stakingPool = await upgrades.deployProxy(
    StakingPool,
    [
      governanceToken.address,
      usdc.address, // Reward token (USDC)
      ethers.utils.parseEther("1") // 1 token per block reward
    ],
    { initializer: "initialize" }
  );
  await stakingPool.deployed();
  console.log("StakingPool deployed to:", stakingPool.address);

  // Save deployment addresses
  const deploymentInfo = {
    network: await ethers.provider.getNetwork(),
    deployer: deployer.address,
    contracts: {
      USDC: usdc.address,
      USDT: usdt.address,
      GovernanceToken: governanceToken.address,
      Verifier: verifier.address,
      StateManager: stateManager.address,
      Bridge: bridge.address,
      ConsumerWalletImpl: consumerWalletImpl.address,
      MerchantWalletImpl: merchantWalletImpl.address,
      WalletFactory: walletFactory.address,
      NameRegistry: nameRegistry.address,
      PhoneResolver: phoneResolver.address,
      StakingPool: stakingPool.address
    }
  };

  console.log("\n=== Deployment Summary ===");
  console.log(JSON.stringify(deploymentInfo, null, 2));

  // Verify contracts on Etherscan (if not local network)
  if (network.name !== "hardhat" && network.name !== "localhost") {
    console.log("\nWaiting for block confirmations...");
    await usdc.deployTransaction.wait(5);
    
    console.log("Verifying contracts on Etherscan...");
    try {
      await hre.run("verify:verify", {
        address: usdc.address,
        constructorArguments: ["USD Coin", "USDC", 6],
      });
    } catch (error) {
      console.log("Verification failed:", error.message);
    }
  }
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
