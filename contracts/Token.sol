pragma solidity 0.7.0;
// SPDX-License-Identifier: UNLICENSED

import "./IERC20.sol";
import "./IMintableToken.sol";
import "./IDividends.sol";
import "./SafeMath.sol";

contract Token is IERC20, IMintableToken, IDividends {
  // ------------------------------------------ //
  // ----- BEGIN: DO NOT EDIT THIS SECTION ---- //
  // ------------------------------------------ //
  using SafeMath for uint256;
  uint256 public totalSupply;
  uint256 public decimals = 18;
  string public name = "Test token";
  string public symbol = "TEST";
  mapping (address => uint256) public balanceOf;
  // ------------------------------------------ //
  // ----- END: DO NOT EDIT THIS SECTION ------ //  
  // ------------------------------------------ //

  // Additional state variables for ERC20 and dividend functionality
  mapping(address => mapping(address => uint256)) private allowances;
  
  // Dividend and holder tracking
  address[] private holders;
  mapping(address => bool) private isHolder;
  
  // Gas-efficient cumulative dividend model
  uint256 private cumulativeDividendPerToken = 0;
  mapping(address => uint256) private lastDividendUpdate; // holder => cumulative value when last updated
  mapping(address => uint256) private pendingDividends; // holder => pending withdrawal amount

  // Events
  event Transfer(address indexed from, address indexed to, uint256 value);
  event Approval(address indexed owner, address indexed spender, uint256 value);

  // Helper functions for holder management
  function addHolder(address holder) private {
    if (!isHolder[holder] && balanceOf[holder] > 0) {
      holders.push(holder);
      isHolder[holder] = true;
    }
  }
  
  // Update dividend balance for a holder using cumulative model
  function updateDividendBalance(address holder) private {
    uint256 currentBalance = balanceOf[holder];
    if (currentBalance > 0) {
      uint256 newDividends = (cumulativeDividendPerToken.sub(lastDividendUpdate[holder])).mul(currentBalance).div(1e18);
      pendingDividends[holder] = pendingDividends[holder].add(newDividends);
    }
    lastDividendUpdate[holder] = cumulativeDividendPerToken;
  }

  function removeHolder(address holder) private {
    if (isHolder[holder] && balanceOf[holder] == 0) {
      // Find and remove the holder
      for (uint256 i = 0; i < holders.length; i++) {
        if (holders[i] == holder) {
          // Swap with last element and pop
          holders[i] = holders[holders.length - 1];
          holders.pop();
          isHolder[holder] = false;
          break;
        }
      }
    }
  }

  // IERC20

  function allowance(address owner, address spender) external view override returns (uint256) {
    return allowances[owner][spender];
  }

  function transfer(address to, uint256 value) external override returns (bool) {
    require(balanceOf[msg.sender] >= value, "Insufficient balance");
    require(to != address(0), "Transfer to zero address");
    
    // Update dividend balances for affected holders
    updateDividendBalance(msg.sender);
    updateDividendBalance(to);
    
    balanceOf[msg.sender] = balanceOf[msg.sender].sub(value);
    balanceOf[to] = balanceOf[to].add(value);
    
    // Update holder lists
    removeHolder(msg.sender);
    addHolder(to);
    
    emit Transfer(msg.sender, to, value);
    return true;
  }

  function approve(address spender, uint256 value) external override returns (bool) {
    allowances[msg.sender][spender] = value;
    emit Approval(msg.sender, spender, value);
    return true;
  }

  function transferFrom(address from, address to, uint256 value) external override returns (bool) {
    require(balanceOf[from] >= value, "Insufficient balance");
    require(allowances[from][msg.sender] >= value, "Insufficient allowance");
    require(to != address(0), "Transfer to zero address");
    
    // Update dividend balances for affected holders
    updateDividendBalance(from);
    updateDividendBalance(to);
    
    balanceOf[from] = balanceOf[from].sub(value);
    allowances[from][msg.sender] = allowances[from][msg.sender].sub(value);
    balanceOf[to] = balanceOf[to].add(value);
    
    // Update holder lists
    removeHolder(from);
    addHolder(to);
    
    emit Transfer(from, to, value);
    return true;
  }

  // IMintableToken

  function mint() external payable override {
    require(msg.value > 0, "No ETH sent");

    // Update dividend balance for the minter
    updateDividendBalance(msg.sender);
    
    balanceOf[msg.sender] = balanceOf[msg.sender].add(msg.value);
    totalSupply = totalSupply.add(msg.value);
    
    addHolder(msg.sender);
    
    emit Transfer(address(0), msg.sender, msg.value);
  }

  function burn(address payable dest) external override {
    uint256 burnAmount = balanceOf[msg.sender];
    require(burnAmount > 0, "No tokens to burn");
    require(address(this).balance >= burnAmount, "Insufficient contract balance");
    
    // Update dividend balance before burning
    updateDividendBalance(msg.sender);
    
    balanceOf[msg.sender] = 0;
    totalSupply = totalSupply.sub(burnAmount);
    
    removeHolder(msg.sender);
    
    // Send ETH to destination
    dest.transfer(burnAmount);
    
    emit Transfer(msg.sender, address(0), burnAmount);
  }

  // IDividends

  function getNumTokenHolders() external view override returns (uint256) {
    return holders.length;
  }

  function getTokenHolder(uint256 index) external view override returns (address) {
    require(index >= 1, "Index must be 1-based");
    require(index <= holders.length, "Index out of bounds");
    return holders[index - 1]; // Convert to 0-based index
  }

  function recordDividend() external payable override {
    require(msg.value > 0, "No dividend payment");
    require(totalSupply > 0, "No token supply");
    
    // Add dividend per token (scaled by 1e18 for precision)
    uint256 dividendPerToken = msg.value.mul(1e18).div(totalSupply);
    cumulativeDividendPerToken = cumulativeDividendPerToken.add(dividendPerToken);
  }

  function getWithdrawableDividend(address payee) external view override returns (uint256) {
    uint256 currentBalance = balanceOf[payee];
    uint256 newDividends = (cumulativeDividendPerToken.sub(lastDividendUpdate[payee])).mul(currentBalance).div(1e18);
    return pendingDividends[payee].add(newDividends);
  }

  function withdrawDividend(address payable dest) external override {
    // Update dividend balance first
    updateDividendBalance(msg.sender);
    
    uint256 withdrawable = pendingDividends[msg.sender];
    require(withdrawable > 0, "No dividends to withdraw");
    require(address(this).balance >= withdrawable, "Insufficient contract balance");
    
    // Clear pending dividends
    pendingDividends[msg.sender] = 0;
    
    dest.transfer(withdrawable);
  }
}