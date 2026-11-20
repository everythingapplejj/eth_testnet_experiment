// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract TokenMarketplace is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable illiniToken;
    address public immutable owner;

    struct Product {
        string name;
        uint256 price;
        uint256 stock;
    }
    Product[] private products;
    event ProductAdded(uint256 indexed id, string name, uint256 price, uint256 stock);
    event PriceUpdated(uint256 indexed id, uint256 price);
    event Purchased(address indexed buyer, uint256 indexed id, uint256 price);
    modifier onlyOwner() {
        require(msg.sender == owner, "TokenMarketplace: only owner");
        _;
    }

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "TokenMarketplace: zero token address");
        require(tokenAddress.code.length > 0, "TokenMarketplace: token is not a contract");
        illiniToken = IERC20(tokenAddress);
        owner = msg.sender;
    }

    function addProduct(string calldata name, uint256 price, uint256 stock)
        external
        onlyOwner
        returns (uint256 id)
    {
        require(bytes(name).length > 0 && price > 0, "TokenMarketplace: invalid product");
        id = products.length;
        products.push(Product(name, price, stock));
        emit ProductAdded(id, name, price, stock);
    }

    function updateProductPrice(uint256 id, uint256 price) external onlyOwner {
        require(id < products.length, "TokenMarketplace: invalid product ID");
        require(price > 0, "TokenMarketplace: zero price");
        products[id].price = price;
        emit PriceUpdated(id, price);
    }

    function buyProduct(uint256 id) external nonReentrant {
        require(id < products.length, "TokenMarketplace: invalid product ID");
        Product storage p = products[id];
        require(p.stock > 0, "TokenMarketplace: out of stock");
        p.stock--;
        illiniToken.safeTransferFrom(msg.sender, owner, p.price);
        emit Purchased(msg.sender, id, p.price);
    }

    function getProduct(uint256 id) external view returns (Product memory) {
        require(id < products.length, "TokenMarketplace: invalid product ID");
        return products[id];
    }
}
