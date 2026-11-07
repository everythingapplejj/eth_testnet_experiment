// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

//* Code Written by Jiwoong Jung (JJ)

//* This codebase is about creating IlliniToken using and managed by smart contracts. 
//* Check https://sepolia.etherscan.io/token/0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63 for more information on the blockchain. 

// IlliniToken Project — Program 1: IlliniToken.sol (ERC-20 Cryptocurrency)
//
// Objective:
// Create the IlliniToken (ILT) ERC-20 token with an initial supply of 1,000,000 ILT,
// administrator-controlled minting, token burning, and standard ERC-20 transfers,
// balances, total-supply tracking, and events.
//
// See "Program 1" in README.md for the functional requirements, expected
// functions, and suggested test cases.

//* Creating Contract Object
contract IlliniToken {

    string public constant name = "IlliniToken";
    string public constant symbol = "ILT"; //* Symbol for the illinitoken 
    uint8 public constant decimals = 18;


    uint256 public totalSupply;
    address public immutable owner;

    //* Account balances and spending allowance

    mapping(address => uint256) private _balances; 
    mapping(address => mapping(address => uint256)) private _allowances;

    //*  ERC 20 Events

    event Transfer(address indexed from, address indexed to, uint256 value); //* this is the transfer function from --> to with value
    event Approval(address indexed tokenOwner, address indexed spender, uint256 value); //* this is how the tokenowner lets the spender spend a certain allowance.

    modifier onlyOwner() {
        require(msg.sender == owner, "IlliniToken: caller is not the owner");
        _;
    }

    constructor () {
        owner = msg.sender;
        _mint(msg.sender, 1_000_000 * 10 ** uint256(decimals));
    }

    //* ERC 20 read operations:

    function balanceOf(address account) public view returns (uint256) {
        return _balances[account];
    }

    function allowance(address tokenOwner, address spender) public view returns (uint256) {
        return _allowances[tokenOwner][spender];
    }


    // * ERC 20 write operations

    function transfer(address to,  uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        require(spender != address(0), "IlliniToken: approve to zero address");

        _allowances[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 permitted = _allowances[from][msg.sender];
        require(permitted >= amount, "IlliniToken: insufficient allowance");

        //* this is the case where maximum approval acts as an unlimited allowance
        if (permitted != type(uint256).max) {
            unchecked {
                _allowances[from][msg.sender] = permitted - amount;
            }
            emit Approval(from, msg.sender, _allowances[from][msg.sender]);
        }

        _transfer(from, to , amount);
        return true; 
     }

     //* Illini token extensions

     function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
     }
     
     function burn(uint256 amount) external {
        uint256 accountBalance = _balances[msg.sender];
        require(accountBalance >= amount, "IlliniToken: burn exceeds balance");
     
        unchecked {
            _balances[msg.sender] = accountBalance - amount;
        } 

        totalSupply -= amount;

        emit Transfer(msg.sender, address(0), amount);

    }

    //* Internal Accounting

    function _transfer(address from, address to, uint256 amount) private {
        require(from != address(0), "IlliniToken: transfer from zero address");
        require(to !=  address(0), "IlliniToken: transfer to zero address");

        uint256 fromBalance = _balances[from];
        require(fromBalance >= amount, "IlliniToken: insufficient balance");

        unchecked {
            _balances[from] = fromBalance - amount;
        }

        _balances[to] += amount;

        emit Transfer(from, to, amount); 
    }


    function _mint(address to, uint256 amount) private {
        require(to != address(0), "IlliniToken: mint to zero address");

        totalSupply += amount;
        _balances[to] += amount;
        
        emit Transfer(address(0), to, amount);
    }

}
