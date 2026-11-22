-- ORDER ENTRY – Phần E, Microsoft SQL Server
-- Trong SSMS, chọn một database thử trống và chạy toàn bộ file một lần.
-- Bật Ctrl+M trước khi chạy để xem Actual Execution Plan.
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

-- 1. Tạo các bảng danh mục
CREATE TABLE dbo.Customer (
 CustomerIdentifier varchar(12) PRIMARY KEY,
 CustomerName nvarchar(100) NOT NULL,
 CustomerTelephoneNumber varchar(20) NOT NULL,
 CustomerStreetAddress nvarchar(160) NOT NULL,
 CustomerCity nvarchar(80) NOT NULL, CustomerState nvarchar(80) NOT NULL,
 CustomerZipCode varchar(12) NOT NULL, CustomerCreditRating char(1) NOT NULL
);
CREATE TABLE dbo.Credit_Card (
 CardNumber varchar(19) PRIMARY KEY, CustomerIdentifier varchar(12) NOT NULL,
 CardName nvarchar(100) NOT NULL, PreferredOption bit NOT NULL DEFAULT 0,
 UNIQUE (CustomerIdentifier, CardNumber),
 FOREIGN KEY (CustomerIdentifier) REFERENCES dbo.Customer(CustomerIdentifier)
);
CREATE TABLE dbo.Advertised_Item (
 ItemNumber int PRIMARY KEY, ItemDescription nvarchar(150) NOT NULL,
 ItemDepartment varchar(12) NOT NULL, ItemWeight decimal(9,3) NOT NULL,
 ItemColor nvarchar(30) NOT NULL, ItemPrice decimal(12,2) NOT NULL,
 CHECK (ItemWeight >= 0 AND ItemPrice >= 0)
);
CREATE TABLE dbo.Supplier (
 SupplierID int PRIMARY KEY, SupplierName nvarchar(100) NOT NULL UNIQUE,
 SupplierStreetAddress nvarchar(160) NOT NULL, SupplierCity nvarchar(80) NOT NULL,
 SupplierState nvarchar(80) NOT NULL, SupplierZipCode varchar(12) NOT NULL
);

-- 2. Tạo bảng đơn hàng và báo giá
CREATE TABLE dbo.SalesOrder (
 OrderNumber int PRIMARY KEY, CustomerIdentifier varchar(12) NOT NULL,
 CardNumber varchar(19) NOT NULL, CustomerTelephoneNumber varchar(20) NOT NULL,
 OrderDate date NOT NULL, ShippingStreetAddress nvarchar(160) NOT NULL,
 ShippingCity nvarchar(80) NOT NULL, ShippingState nvarchar(80) NOT NULL,
 ShippingZipCode varchar(12) NOT NULL, ShippingDate date NULL,
 CHECK (ShippingDate IS NULL OR ShippingDate >= OrderDate),
 FOREIGN KEY (CustomerIdentifier, CardNumber)
   REFERENCES dbo.Credit_Card(CustomerIdentifier, CardNumber)
);
CREATE TABLE dbo.Ordered_Item (
 ItemNumber int NOT NULL REFERENCES dbo.Advertised_Item(ItemNumber),
 OrderNumber int NOT NULL REFERENCES dbo.SalesOrder(OrderNumber),
 QuantityOrdered int NOT NULL CHECK (QuantityOrdered > 0),
 SellingPrice decimal(12,2) NOT NULL CHECK (SellingPrice >= 0),
 ShippingDate date NULL, PRIMARY KEY (ItemNumber, OrderNumber)
);
CREATE TABLE dbo.Restock_Item (
 ItemNumber int NOT NULL REFERENCES dbo.Advertised_Item(ItemNumber),
 SupplierID int NOT NULL REFERENCES dbo.Supplier(SupplierID),
 PurchasePrice decimal(12,2) NOT NULL CHECK (PurchasePrice >= 0),
 PRIMARY KEY (ItemNumber, SupplierID)
);

-- 3. Sinh dữ liệu danh mục
CREATE TABLE #N (n int PRIMARY KEY);
WITH d(x) AS (SELECT x FROM (VALUES (0),(1),(2),(3),(4),
 (5),(6),(7),(8),(9)) v(x))
INSERT #N SELECT 1+a.x+10*b.x+100*c.x+1000*e.x
FROM d a CROSS JOIN d b CROSS JOIN d c CROSS JOIN d e;

INSERT dbo.Customer SELECT CONCAT('KH',n), CONCAT(N'Khách ',n), '0900000000',
 N'12 Trần Phú', N'Huế', N'Huế', '53000','A' FROM #N WHERE n<=1000;
INSERT dbo.Credit_Card SELECT CONCAT('TEST',n,'-',k), CONCAT('KH',n),
 CONCAT(N'Thẻ ',k), IIF(k=1 AND n<1000,1,0)
FROM #N CROSS JOIN (VALUES(1),(2),(3)) s(k) WHERE n<=1000;
INSERT dbo.Advertised_Item SELECT n, CONCAT(N'Sản phẩm ',n),'A',1,
 N'Trắng',100+n FROM #N WHERE n<=500;
INSERT dbo.Supplier SELECT n, CONCAT(N'Nhà cung cấp ',n),N'20 Lê Lợi',
 N'Huế',N'Huế','53000' FROM #N WHERE n<=20;
INSERT dbo.Restock_Item SELECT i.ItemNumber,s.SupplierID,
 50+i.ItemNumber+s.SupplierID
FROM dbo.Advertised_Item i CROSS JOIN dbo.Supplier s;

-- 4. Sinh đơn hàng và tạo thủ tục
INSERT dbo.SalesOrder SELECT n, CONCAT('KH',u),
 CONCAT('TEST',u,'-',k),'0900000000',
 DATEADD(day,(n-1)%365,CAST('20250101' AS date)),
 N'12 Trần Phú',N'Huế',N'Huế','53000',NULL
FROM #N CROSS APPLY (VALUES(1+(n-1)%1000,
 CASE WHEN ((n-1)/1000)%5<3 THEN 1 ELSE 2 END)) z(u,k);
INSERT dbo.Ordered_Item (ItemNumber,OrderNumber,QuantityOrdered,SellingPrice)
SELECT i,n,k,100+i FROM #N CROSS JOIN (VALUES(1),(2),(3)) s(k)
CROSS APPLY (VALUES(1+(n+k-2)%500)) v(i);
GO
CREATE PROCEDURE dbo.TestOrderEntry
 @c varchar(12), @o int, @i int
AS
BEGIN
 SET NOCOUNT ON;

-- 5. Năm truy vấn nghiệp vụ
-- Q1
SELECT COALESCE(SUM(d.QuantityOrdered*d.SellingPrice),0) AS TotalCost
FROM dbo.SalesOrder o LEFT JOIN dbo.Ordered_Item d ON d.OrderNumber=o.OrderNumber
WHERE o.CustomerIdentifier=@c AND o.OrderNumber=@o
GROUP BY o.OrderNumber;

-- Q2
SELECT MIN(PurchasePrice) AS MinPrice FROM dbo.Restock_Item
WHERE ItemNumber=@i;

-- Q3
SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
 c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
 c.CustomerZipCode, c.CustomerCreditRating, t.CardNumber
FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t
 ON t.CustomerIdentifier=c.CustomerIdentifier
WHERE c.CustomerIdentifier=@c ORDER BY t.CardNumber;

-- Q4
SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
 c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
 c.CustomerZipCode, c.CustomerCreditRating, t.CardNumber, t.CardName
FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t
 ON t.CustomerIdentifier=c.CustomerIdentifier AND t.PreferredOption=1
WHERE c.CustomerIdentifier=@c;

-- Q5
SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
 c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
 c.CustomerZipCode, c.CustomerCreditRating, t.CardNumber,
 (SELECT COUNT(*) FROM dbo.SalesOrder o
  WHERE o.CustomerIdentifier=t.CustomerIdentifier
	AND o.CardNumber=t.CardNumber) AS UseCount
FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t
 ON t.CustomerIdentifier=c.CustomerIdentifier
WHERE c.CustomerIdentifier=@c ORDER BY t.CardNumber;
END;
GO

-- 6. So sánh trước và sau khi tạo chỉ mục
PRINT N'A. Trước khi tạo chỉ mục bổ sung';
-- A. Chỉ có các chỉ mục phục vụ PK và UNIQUE
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
EXEC dbo.TestOrderEntry 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOrderEntry 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'B. Sau đây tạo 4 chỉ mục và đo lại';
-- B. Bổ sung chỉ mục theo tải truy vấn
CREATE INDEX IX_Line_Order ON dbo.Ordered_Item(OrderNumber)
 INCLUDE (QuantityOrdered,SellingPrice);
CREATE INDEX IX_Offer_Price ON dbo.Restock_Item(ItemNumber,PurchasePrice);
CREATE UNIQUE INDEX UX_Card_Favorite ON dbo.Credit_Card(CustomerIdentifier)
 INCLUDE (CardNumber,CardName) WHERE PreferredOption=1;
CREATE INDEX IX_Order_Card ON dbo.SalesOrder(CustomerIdentifier,CardNumber);
GO
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
EXEC dbo.TestOrderEntry 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOrderEntry 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Biên: KH1000 chưa chọn thẻ yêu thích (Q4).
EXEC dbo.TestOrderEntry 'KH1000',1000,1;

