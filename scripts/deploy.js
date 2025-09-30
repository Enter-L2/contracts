const fs = require("fs");
const path = require("path");
const hre = require("hardhat");

async function main() {
  const { ethers, network } = hre;
  const [deployer] = await ethers.getSigners();
  
  const balance = await ethers.provider.getBalance(deployer.address);
  console.log("Deploying contracts with the account:", deployer.address);
  console.log("Account balance:", balance.toString());

  // Deploy mock tokens for testing (USDC/USDT)
  const MockERC20 = await ethers.getContractFactory("MockERC20");
  const usdc = await MockERC20.deploy("USD Coin", "USDC", 6);
  await usdc.waitForDeployment();
  const usdcAddress = await usdc.getAddress();
  console.log("USDC deployed to:", usdcAddress);

  const usdt = await MockERC20.deploy("Tether USD", "USDT", 6);
  await usdt.waitForDeployment();
  const usdtAddress = await usdt.getAddress();
  console.log("USDT deployed to:", usdtAddress);

  // Deploy governance token
  const governanceToken = await MockERC20.deploy("Enter L2 Token", "ENTER", 18);
  await governanceToken.waitForDeployment();
  const governanceTokenAddress = await governanceToken.getAddress();
  console.log("Governance Token deployed to:", governanceTokenAddress);

  // Deploy Verifier (mock for now)
  const MockVerifier = await ethers.getContractFactory("MockVerifier");
  const verifier = await MockVerifier.deploy();
  await verifier.waitForDeployment();
  const verifierAddress = await verifier.getAddress();
  console.log("Verifier deployed to:", verifierAddress);

  // Deploy StateManager
  const StateManager = await ethers.getContractFactory("StateManager");
  const genesisStateRoot = ethers.keccak256(ethers.toUtf8Bytes("genesis"));
  const stateManager = await StateManager.deploy();
  await stateManager.waitForDeployment();
  const stateManagerAddress = await stateManager.getAddress();
  await (await stateManager.initialize(verifierAddress, genesisStateRoot)).wait();
  console.log("StateManager deployed & initialized at:", stateManagerAddress);

  // Deploy Bridge
  const Bridge = await ethers.getContractFactory("Bridge");
  const bridge = await Bridge.deploy();
  await bridge.waitForDeployment();
  const bridgeAddress = await bridge.getAddress();
  await (await bridge.initialize(verifierAddress)).wait();
  console.log("Bridge deployed & initialized at:", bridgeAddress);

  // Add supported tokens to bridge
  await bridge.addSupportedToken(usdcAddress);
  await bridge.addSupportedToken(usdtAddress);
  console.log("Added USDC and USDT as supported tokens");

  // Deploy wallet implementations
  const ConsumerWallet = await ethers.getContractFactory("ConsumerWallet");
  const consumerWalletImpl = await ConsumerWallet.deploy();
  await consumerWalletImpl.waitForDeployment();
  const consumerWalletImplAddress = await consumerWalletImpl.getAddress();
  console.log("ConsumerWallet implementation deployed to:", consumerWalletImplAddress);

  const MerchantWallet = await ethers.getContractFactory("MerchantWallet");
  const merchantWalletImpl = await MerchantWallet.deploy();
  await merchantWalletImpl.waitForDeployment();
  const merchantWalletImplAddress = await merchantWalletImpl.getAddress();
  console.log("MerchantWallet implementation deployed to:", merchantWalletImplAddress);

  // Deploy WalletFactory
  const WalletFactory = await ethers.getContractFactory("WalletFactory");
  const walletFactory = await WalletFactory.deploy();
  await walletFactory.waitForDeployment();
  const walletFactoryAddress = await walletFactory.getAddress();
  await (await walletFactory.initialize(consumerWalletImplAddress, merchantWalletImplAddress)).wait();
  console.log("WalletFactory deployed & initialized at:", walletFactoryAddress);

  // Deploy NameRegistry
  const NameRegistry = await ethers.getContractFactory("NameRegistry");
  const nameRegistry = await NameRegistry.deploy();
  await nameRegistry.waitForDeployment();
  const nameRegistryAddress = await nameRegistry.getAddress();
  await (
    await nameRegistry.initialize(
      ethers.parseEther("0.01"),
      ethers.parseEther("0.005"),
      365 * 24 * 60 * 60,
      30 * 24 * 60 * 60
    )
  ).wait();
  console.log("NameRegistry deployed & initialized at:", nameRegistryAddress);

  // Deploy PhoneResolver
  const PhoneResolver = await ethers.getContractFactory("PhoneResolver");
  const phoneResolver = await PhoneResolver.deploy();
  await phoneResolver.waitForDeployment();
  const phoneResolverAddress = await phoneResolver.getAddress();
  await (
    await phoneResolver.initialize(
      ethers.parseEther("0.001"),
      24 * 60 * 60
    )
  ).wait();
  console.log("PhoneResolver deployed & initialized at:", phoneResolverAddress);

  // Deploy StakingPool
  const StakingPool = await ethers.getContractFactory("StakingPool");
  const stakingPool = await StakingPool.deploy();
  await stakingPool.waitForDeployment();
  const stakingPoolAddress = await stakingPool.getAddress();
  await (
    await stakingPool.initialize(
      governanceTokenAddress,
      usdcAddress,
      ethers.parseEther("1")
    )
  ).wait();
  console.log("StakingPool deployed & initialized at:", stakingPoolAddress);

  // Save deployment addresses
  const deployedNetwork = await ethers.provider.getNetwork();
  const deploymentInfo = {
    network: {
      name: network.name,
      chainId: deployedNetwork.chainId.toString()
    },
    deployer: deployer.address,
    contracts: {
      USDC: usdcAddress,
      USDT: usdtAddress,
      GovernanceToken: governanceTokenAddress,
      Verifier: verifierAddress,
      StateManager: stateManagerAddress,
      Bridge: bridgeAddress,
      ConsumerWalletImpl: consumerWalletImplAddress,
      MerchantWalletImpl: merchantWalletImplAddress,
      WalletFactory: walletFactoryAddress,
      NameRegistry: nameRegistryAddress,
      PhoneResolver: phoneResolverAddress,
      StakingPool: stakingPoolAddress
    }
  };

  console.log("\n=== Deployment Summary ===");
  console.log(JSON.stringify(deploymentInfo, null, 2));

  const outputDir = path.join(__dirname, "../deployments", network.name || "unknown");
  fs.mkdirSync(outputDir, { recursive: true });
  const outputPath = path.join(outputDir, "addresses.json");
  fs.writeFileSync(outputPath, JSON.stringify(deploymentInfo, null, 2));
  console.log(`Deployment addresses written to ${outputPath}`);

  // Verify contracts on Etherscan (if not local network)
  if (network.name !== "hardhat" && network.name !== "localhost") {
    console.log("\nWaiting for block confirmations...");
    const deploymentTx = usdc.deploymentTransaction();
    if (deploymentTx) {
      await deploymentTx.wait(5);
    }

    console.log("Verifying contracts on Etherscan...");
    try {
      await hre.run("verify:verify", {
        address: usdcAddress,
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
