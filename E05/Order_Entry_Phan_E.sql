-- ORDER ENTRY – Phần E, Microsoft SQL Server
-- Trong SSMS, chọn một database thử trống và chạy toàn bộ file một lần.
-- Sau khi chạy, mở Messages, tìm “ĐO | PA0 | KH1” và đọc từng Q.
-- Results chứa kết quả nghiệp vụ. Mỗi lần chạy lại từ đầu cần database thử trống.
-- Bật Ctrl+M trước khi chạy để xem Actual Execution Plan.
-- Tùy chọn: tạo lại database thực nghiệm OrderEntry_PhanE_Test.
-- Nếu chạy trong database thử trống đã chọn ở SSMS, giữ nguyên các dòng chú thích.
-- Khi cần làm lại từ đầu, bỏ tiền tố "-- " ở các dòng lệnh bên dưới.
-- DROP DATABASE xóa toàn bộ dữ liệu của database có đúng tên này.
-- USE [master];
-- GO
-- IF DB_ID(N'OrderEntry_PhanE_Test') IS NOT NULL
--     DROP DATABASE [OrderEntry_PhanE_Test];
-- GO
-- CREATE DATABASE [OrderEntry_PhanE_Test];
-- GO
-- USE [OrderEntry_PhanE_Test];
-- GO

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
 CustomerCreditCardNumber varchar(19) PRIMARY KEY, CustomerCreditCardName nvarchar(100) NOT NULL
);
CREATE TABLE dbo.Advertised_Item (
 ItemNumber int PRIMARY KEY, ItemDescription nvarchar(150) NOT NULL,
 ItemDepartment varchar(12) NOT NULL, ItemWeight decimal(9,3) NOT NULL,
 ItemColor nvarchar(30) NOT NULL, ItemPrice decimal(12,2) NOT NULL,
 CHECK (ItemWeight > 0 AND ItemPrice >= 0)
);
CREATE TABLE dbo.Supplier (
 SupplierID int PRIMARY KEY, SupplierName nvarchar(100) NOT NULL UNIQUE,
 SupplierStreetAddress nvarchar(160) NOT NULL, SupplierCity nvarchar(80) NOT NULL,
 SupplierState nvarchar(80) NOT NULL, SupplierZipCode varchar(12) NOT NULL
);

-- 2. Tạo bảng đơn hàng và báo giá
CREATE TABLE dbo.[Order] (
 OrderNumber int PRIMARY KEY, CustomerIdentifier varchar(12) NOT NULL,
 CustomerCreditCardNumber varchar(19) NOT NULL, CustomerTelephoneNumber varchar(20) NOT NULL,
 OrderDate date NOT NULL, ShippingStreetAddress nvarchar(160) NOT NULL,
 ShippingCity nvarchar(80) NOT NULL, ShippingState nvarchar(80) NOT NULL,
 ShippingZipCode varchar(12) NOT NULL, ShippingDate date NULL,
 CHECK (ShippingDate IS NULL OR ShippingDate >= OrderDate),
 FOREIGN KEY (CustomerIdentifier) REFERENCES dbo.Customer(CustomerIdentifier),
 FOREIGN KEY (CustomerCreditCardNumber) REFERENCES dbo.Credit_Card(CustomerCreditCardNumber)
);
CREATE TABLE dbo.Ordered_Item (
 ItemNumber int NOT NULL REFERENCES dbo.Advertised_Item(ItemNumber),
 OrderNumber int NOT NULL REFERENCES dbo.[Order](OrderNumber),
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
INSERT dbo.Credit_Card SELECT CONCAT('TEST',n,'-',k), CONCAT(N'Thẻ ',k)
FROM #N CROSS JOIN (VALUES(1),(2),(3)) s(k) WHERE n<=1000;
INSERT dbo.Advertised_Item SELECT n, CONCAT(N'Sản phẩm ',n),'A',1,
 N'Trắng',100+n FROM #N WHERE n<=500;
INSERT dbo.Supplier SELECT n, CONCAT(N'Nhà cung cấp ',n),N'20 Lê Lợi',
 N'Huế',N'Huế','53000' FROM #N WHERE n<=20;
INSERT dbo.Restock_Item SELECT i.ItemNumber,s.SupplierID,
 50+i.ItemNumber+s.SupplierID
FROM dbo.Advertised_Item i CROSS JOIN dbo.Supplier s;

-- 4. Sinh đơn hàng và tạo thủ tục
INSERT dbo.[Order] SELECT n, CONCAT('KH',u),
 CONCAT('TEST',u,'-',k),'0900000000',
 DATEADD(day,(n-1)%365,CAST('20250101' AS date)),
 N'12 Trần Phú',N'Huế',N'Huế','53000',NULL
FROM #N CROSS APPLY (VALUES(1+(n-1)%1000,
 CASE WHEN ((n-1)/1000)%5<3 THEN 1 ELSE 2 END)) z(u,k);
INSERT dbo.Ordered_Item (ItemNumber,OrderNumber,QuantityOrdered,SellingPrice)
SELECT i,n,k,100+i FROM #N CROSS JOIN (VALUES(1),(2),(3)) s(k)
CROSS APPLY (VALUES(1+(n+k-2)%500)) v(i);
GO

CREATE PROCEDURE dbo.TestOriginal @c varchar(12), @o int, @i int AS
BEGIN
SET NOCOUNT ON;
-- Q1
PRINT N'Q1 | Tổng tiền đơn';
SELECT o.OrderNumber,o.CustomerIdentifier,COALESCE(SUM(d.QuantityOrdered*d.SellingPrice),0) AS OrderTotal
FROM dbo.[Order] o LEFT JOIN dbo.Ordered_Item d ON d.OrderNumber=o.OrderNumber
WHERE o.OrderNumber=@o AND o.CustomerIdentifier=@c GROUP BY o.OrderNumber,o.CustomerIdentifier;
-- Q2
PRINT N'Q2 | Giá cung ứng thấp nhất';
SELECT a.ItemNumber,MIN(r.PurchasePrice) AS LowestPurchasePrice
FROM dbo.Advertised_Item a LEFT JOIN dbo.Restock_Item r ON r.ItemNumber=a.ItemNumber
WHERE a.ItemNumber=@i GROUP BY a.ItemNumber;
-- Q3: chỉ biết các thẻ từng xuất hiện trên đơn.
PRINT N'Q3 | Tất cả số thẻ';
SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,x.CustomerCreditCardNumber FROM dbo.Customer c
LEFT JOIN (SELECT DISTINCT CustomerIdentifier,CustomerCreditCardNumber FROM dbo.[Order]) x
  ON x.CustomerIdentifier=c.CustomerIdentifier WHERE c.CustomerIdentifier=@c ORDER BY x.CustomerCreditCardNumber;
PRINT N'Q4 | Không áp dụng ở PA0: chưa lưu lựa chọn thẻ. Ghi N/A.';
-- Q5: chỉ đếm được các thẻ đã dùng.
PRINT N'Q5 | Số lần dùng từng thẻ';
SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,t.CustomerCreditCardNumber,t.CustomerCreditCardName,x.UsageCount FROM dbo.Customer c
LEFT JOIN (SELECT CustomerIdentifier,CustomerCreditCardNumber,COUNT_BIG(*) AS UsageCount FROM dbo.[Order]
           GROUP BY CustomerIdentifier,CustomerCreditCardNumber) x ON x.CustomerIdentifier=c.CustomerIdentifier
LEFT JOIN dbo.Credit_Card t ON t.CustomerCreditCardNumber=x.CustomerCreditCardNumber
WHERE c.CustomerIdentifier=@c ORDER BY t.CustomerCreditCardNumber;
END;
GO

PRINT N'PA0 – lược đồ gốc';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
PRINT N'Làm ấm – bỏ qua phần này khi ghi số liệu';
EXEC dbo.TestOriginal 'KH1',1,1 WITH RECOMPILE;
EXEC dbo.TestOriginal 'KH1000',1000,1 WITH RECOMPILE;

PRINT N'ĐO | PA0 | KH1 | đơn 1 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOriginal 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'ĐO | PA0 | KH1000 | đơn 1000 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOriginal 'KH1000',1000,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

ALTER TABLE dbo.Credit_Card ADD CustomerIdentifier varchar(12) NULL,
 PreferredOption bit NOT NULL DEFAULT 0, UsageCount bigint NOT NULL DEFAULT 0 CHECK (UsageCount>=0);
ALTER TABLE dbo.[Order] ADD OrderTotal decimal(28,2) NOT NULL DEFAULT 0 CHECK (OrderTotal>=0);
ALTER TABLE dbo.Advertised_Item ADD LowestPurchasePrice decimal(12,2) NULL CHECK (LowestPurchasePrice>=0);
GO

-- Quyền sở hữu được nạp từ quy tắc tạo thẻ thử, kể cả thẻ chưa từng dùng.
UPDATE t SET CustomerIdentifier=CONCAT('KH',n.n),
 PreferredOption=IIF(s.k=1 AND n.n<=800,1,0)
FROM #N n CROSS JOIN (VALUES(1),(2),(3)) s(k)
JOIN dbo.Credit_Card t ON t.CustomerCreditCardNumber=CONCAT('TEST',n.n,'-',s.k)
WHERE n.n<=1000;
ALTER TABLE dbo.Credit_Card ALTER COLUMN CustomerIdentifier varchar(12) NOT NULL;
ALTER TABLE dbo.Credit_Card ADD FOREIGN KEY(CustomerIdentifier) REFERENCES dbo.Customer(CustomerIdentifier),
 UNIQUE(CustomerIdentifier,CustomerCreditCardNumber);
ALTER TABLE dbo.[Order] ADD FOREIGN KEY(CustomerIdentifier,CustomerCreditCardNumber)
 REFERENCES dbo.Credit_Card(CustomerIdentifier,CustomerCreditCardNumber);
CREATE UNIQUE INDEX UX_Card_Favorite ON dbo.Credit_Card(CustomerIdentifier)
 INCLUDE(CustomerCreditCardNumber,CustomerCreditCardName) WHERE PreferredOption=1;
UPDATE o SET OrderTotal=COALESCE((SELECT SUM(d.QuantityOrdered*d.SellingPrice)
 FROM dbo.Ordered_Item d WHERE d.OrderNumber=o.OrderNumber),0) FROM dbo.[Order] o;
UPDATE a SET LowestPurchasePrice=(SELECT MIN(r.PurchasePrice) FROM dbo.Restock_Item r
 WHERE r.ItemNumber=a.ItemNumber) FROM dbo.Advertised_Item a;
UPDATE t SET UsageCount=(SELECT COUNT_BIG(*) FROM dbo.[Order] o WHERE o.CustomerCreditCardNumber=t.CustomerCreditCardNumber)
 FROM dbo.Credit_Card t;
GO

-- E.2: kiểm tra tỷ lệ khách đã chọn thẻ trên toàn bộ tập khách hàng.
IF (SELECT COUNT(*) FROM dbo.Customer) <> 1000
 OR (SELECT COUNT(DISTINCT CustomerIdentifier) FROM dbo.Credit_Card WHERE PreferredOption=1) <> 800
 THROW 51007,N'Sai tỷ lệ khách có thẻ yêu thích (yêu cầu 800/1.000).',1;
PRINT N'Dữ liệu thử: 800/1.000 khách có thẻ yêu thích, 3 thẻ/khách.';
GO

-- E.1: gán người dùng ứng dụng vào role này khi triển khai.
-- Ví dụ: ALTER ROLE OrderEntryApp ADD MEMBER [TenDatabaseUserCuaUngDung];
CREATE ROLE OrderEntryApp AUTHORIZATION dbo;
DENY UPDATE ON OBJECT::dbo.[Order] (OrderTotal) TO OrderEntryApp;
DENY UPDATE ON OBJECT::dbo.Advertised_Item (LowestPurchasePrice) TO OrderEntryApp;
DENY UPDATE ON OBJECT::dbo.Credit_Card (UsageCount) TO OrderEntryApp;
GO

CREATE TRIGGER dbo.TR_LineTotal ON dbo.Ordered_Item AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 WITH Delta AS (
   SELECT OrderNumber,QuantityOrdered*SellingPrice AS Amount FROM inserted
   UNION ALL SELECT OrderNumber,-(QuantityOrdered*SellingPrice) FROM deleted
 ), Net AS (
   SELECT OrderNumber,SUM(Amount) AS Amount FROM Delta GROUP BY OrderNumber HAVING SUM(Amount)<>0
 )
 UPDATE t SET OrderTotal=t.OrderTotal+n.Amount FROM dbo.[Order] t JOIN Net n ON n.OrderNumber=t.OrderNumber;
END;
GO

CREATE TRIGGER dbo.TR_CardUsage ON dbo.[Order] AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 WITH Delta AS (
   SELECT CustomerCreditCardNumber,CAST(1 AS bigint) AS Amount FROM inserted
   UNION ALL SELECT CustomerCreditCardNumber,-(CAST(1 AS bigint)) FROM deleted
 ), Net AS (
   SELECT CustomerCreditCardNumber,SUM(Amount) AS Amount FROM Delta GROUP BY CustomerCreditCardNumber HAVING SUM(Amount)<>0
 )
 UPDATE t SET UsageCount=t.UsageCount+n.Amount FROM dbo.Credit_Card t JOIN Net n ON n.CustomerCreditCardNumber=t.CustomerCreditCardNumber;
END;
GO

CREATE TRIGGER dbo.TR_OfferMin ON dbo.Restock_Item AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 WITH Affected AS (SELECT ItemNumber FROM inserted UNION SELECT ItemNumber FROM deleted)
 UPDATE a SET LowestPurchasePrice=(SELECT MIN(r.PurchasePrice)
 FROM dbo.Restock_Item r WITH(UPDLOCK,HOLDLOCK) WHERE r.ItemNumber=a.ItemNumber)
 FROM dbo.Advertised_Item a JOIN Affected x ON x.ItemNumber=a.ItemNumber;
END;
GO

CREATE TRIGGER dbo.TR_LineDate ON dbo.Ordered_Item AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 
 IF EXISTS(SELECT 1 FROM inserted d JOIN dbo.[Order] o WITH(UPDLOCK,HOLDLOCK) ON o.OrderNumber=d.OrderNumber WHERE d.ShippingDate<o.OrderDate)
 THROW 51001,N'Ngày gửi dòng hàng trước ngày đặt.',1;
END;
GO

CREATE TRIGGER dbo.TR_OrderDate ON dbo.[Order] AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF NOT UPDATE(OrderDate) RETURN;
 IF EXISTS(SELECT 1 FROM inserted o JOIN dbo.Ordered_Item d WITH(UPDLOCK,HOLDLOCK) ON d.OrderNumber=o.OrderNumber WHERE d.ShippingDate<o.OrderDate)
 THROW 51001,N'Ngày gửi dòng hàng trước ngày đặt.',1;
END;
GO

CREATE PROCEDURE dbo.TestAdjusted @c varchar(12), @o int, @i int, @OnlyQ4 bit = 0 AS
BEGIN
 SET NOCOUNT ON;
 IF @OnlyQ4=0
 BEGIN
 -- Q1
 PRINT N'Q1 | Tổng tiền đơn';
 SELECT OrderNumber,CustomerIdentifier,OrderTotal FROM dbo.[Order]
 WHERE OrderNumber=@o AND CustomerIdentifier=@c;
 -- Q2
 PRINT N'Q2 | Giá cung ứng thấp nhất';
 SELECT ItemNumber,LowestPurchasePrice FROM dbo.Advertised_Item WHERE ItemNumber=@i;
 -- Q3
 PRINT N'Q3 | Tất cả số thẻ';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,t.CustomerCreditCardNumber FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t
 ON t.CustomerIdentifier=c.CustomerIdentifier WHERE c.CustomerIdentifier=@c ORDER BY t.CustomerCreditCardNumber;
 END;
 -- Q4
 PRINT N'Q4 | Thẻ yêu thích';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,x.CustomerCreditCardNumber,x.CustomerCreditCardName
FROM dbo.Customer c OUTER APPLY (
 SELECT TOP (1) t.CustomerCreditCardNumber,t.CustomerCreditCardName FROM dbo.Credit_Card t
 OUTER APPLY (SELECT MAX(o.OrderDate) AS LastUsed FROM dbo.[Order] o
    WHERE o.CustomerIdentifier=t.CustomerIdentifier AND o.CustomerCreditCardNumber=t.CustomerCreditCardNumber) u
 WHERE t.CustomerIdentifier=c.CustomerIdentifier
 ORDER BY t.PreferredOption DESC,t.UsageCount DESC,u.LastUsed DESC,t.CustomerCreditCardNumber
) x WHERE c.CustomerIdentifier=@c;
 IF @OnlyQ4=0
 BEGIN
 -- Q5
 PRINT N'Q5 | Số lần dùng từng thẻ';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,t.CustomerCreditCardNumber,t.CustomerCreditCardName,t.UsageCount
 FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t ON t.CustomerIdentifier=c.CustomerIdentifier
 WHERE c.CustomerIdentifier=@c ORDER BY t.CustomerCreditCardNumber;
 END;
END;
GO

CREATE PROCEDURE dbo.TestOptimized @c varchar(12), @o int, @i int, @OnlyQ4 bit = 0 AS
BEGIN
 SET NOCOUNT ON;
 IF @OnlyQ4=0
 BEGIN
 -- Q1
 PRINT N'Q1 | Tổng tiền đơn';
 SELECT OrderNumber,CustomerIdentifier,OrderTotal FROM dbo.[Order]
 WHERE OrderNumber=@o AND CustomerIdentifier=@c;
 -- Q2
 PRINT N'Q2 | Giá cung ứng thấp nhất';
 SELECT ItemNumber,LowestPurchasePrice FROM dbo.Advertised_Item WHERE ItemNumber=@i;
 -- Q3
 PRINT N'Q3 | Tất cả số thẻ';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,t.CustomerCreditCardNumber FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t
 ON t.CustomerIdentifier=c.CustomerIdentifier WHERE c.CustomerIdentifier=@c ORDER BY t.CustomerCreditCardNumber;
 END;
 -- Q4
 PRINT N'Q4 | Thẻ yêu thích';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,COALESCE(p.CustomerCreditCardNumber,f.CustomerCreditCardNumber) AS CustomerCreditCardNumber,
       COALESCE(p.CustomerCreditCardName,f.CustomerCreditCardName) AS CustomerCreditCardName
FROM dbo.Customer c LEFT JOIN dbo.Credit_Card p
 ON p.CustomerIdentifier=c.CustomerIdentifier AND p.PreferredOption=1
OUTER APPLY (
 SELECT TOP (1) t.CustomerCreditCardNumber,t.CustomerCreditCardName FROM dbo.Credit_Card t
 OUTER APPLY (SELECT TOP (1) o.OrderDate AS LastUsed FROM dbo.[Order] o
   WHERE o.CustomerIdentifier=t.CustomerIdentifier AND o.CustomerCreditCardNumber=t.CustomerCreditCardNumber
   ORDER BY o.OrderDate DESC) u
 WHERE t.CustomerIdentifier=c.CustomerIdentifier AND p.CustomerCreditCardNumber IS NULL
 ORDER BY t.UsageCount DESC,u.LastUsed DESC,t.CustomerCreditCardNumber
) f WHERE c.CustomerIdentifier=@c;
 IF @OnlyQ4=0
 BEGIN
 -- Q5
 PRINT N'Q5 | Số lần dùng từng thẻ';
 SELECT c.CustomerIdentifier, c.CustomerName, c.CustomerTelephoneNumber,
       c.CustomerStreetAddress, c.CustomerCity, c.CustomerState,
       c.CustomerZipCode, c.CustomerCreditRating,t.CustomerCreditCardNumber,t.CustomerCreditCardName,t.UsageCount
 FROM dbo.Customer c LEFT JOIN dbo.Credit_Card t ON t.CustomerIdentifier=c.CustomerIdentifier
 WHERE c.CustomerIdentifier=@c ORDER BY t.CustomerCreditCardNumber;
 END;
END;
GO

PRINT N'PA1 – A/B, gồm chỉ mục duy nhất bảo đảm RB-02';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
PRINT N'Làm ấm – bỏ qua phần này khi ghi số liệu';
EXEC dbo.TestAdjusted 'KH1',1,1 WITH RECOMPILE;
EXEC dbo.TestAdjusted 'KH1000',1000,1 WITH RECOMPILE;

PRINT N'ĐO | PA1 | KH1 | đơn 1 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestAdjusted 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'ĐO | PA1 | KH1000 | đơn 1000 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestAdjusted 'KH1000',1000,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

CREATE INDEX IX_CreditCard_CustomerUsage ON dbo.Credit_Card(CustomerIdentifier,UsageCount DESC,CustomerCreditCardNumber);
CREATE INDEX IX_Order_CardCustomerDate ON dbo.[Order](CustomerCreditCardNumber,CustomerIdentifier,OrderDate DESC);
GO

PRINT N'PA2 – bổ sung chỉ mục phần C';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
PRINT N'Làm ấm – bỏ qua phần này khi ghi số liệu';
EXEC dbo.TestAdjusted 'KH1',1,1 WITH RECOMPILE;
EXEC dbo.TestAdjusted 'KH1000',1000,1 WITH RECOMPILE;

PRINT N'ĐO | PA2 | KH1 | đơn 1 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestAdjusted 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'ĐO | PA2 | KH1000 | đơn 1000 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestAdjusted 'KH1000',1000,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

PRINT N'PA3 – cùng chỉ mục PA2, viết lại Q4';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
PRINT N'Làm ấm – bỏ qua phần này khi ghi số liệu';
EXEC dbo.TestOptimized 'KH1',1,1 WITH RECOMPILE;
EXEC dbo.TestOptimized 'KH1000',1000,1 WITH RECOMPILE;

PRINT N'ĐO | PA3 | KH1 | đơn 1 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOptimized 'KH1',1,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'ĐO | PA3 | KH1000 | đơn 1000 | hàng 1';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.TestOptimized 'KH1000',1000,1 WITH RECOMPILE;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

-- Kiểm tra ngoài khoảng đo, giao dịch thử luôn được hoàn tác.
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRAN;
 IF (SELECT OrderTotal FROM dbo.[Order] WHERE OrderNumber=1)<>614
 OR (SELECT LowestPurchasePrice FROM dbo.Advertised_Item WHERE ItemNumber=1)<>52
 THROW 51002,N'Sai kết quả khởi tạo.',1;
 UPDATE dbo.Ordered_Item SET QuantityOrdered=QuantityOrdered+1 WHERE OrderNumber=1;
 IF (SELECT OrderTotal FROM dbo.[Order] WHERE OrderNumber=1)<>920
 THROW 51003,N'Sai tổng tiền sau khi sửa nhiều dòng.',1;
 DELETE FROM dbo.Restock_Item WHERE ItemNumber=1 AND SupplierID=1;
 IF NOT EXISTS(SELECT 1 FROM dbo.Advertised_Item WHERE ItemNumber=1 AND LowestPurchasePrice=53)
 THROW 51004,N'Sai giá sau khi xóa giá nhỏ nhất.',1;
 DELETE FROM dbo.Restock_Item WHERE ItemNumber=1;
 IF EXISTS(SELECT 1 FROM dbo.Advertised_Item WHERE ItemNumber=1 AND LowestPurchasePrice IS NOT NULL)
 THROW 51005,N'Sai giá khi hết báo giá.',1;
 UPDATE dbo.[Order] SET CustomerCreditCardNumber='TEST1-3' WHERE OrderNumber=1;
 IF (SELECT UsageCount FROM dbo.Credit_Card WHERE CustomerCreditCardNumber='TEST1-1')<>5
 OR (SELECT UsageCount FROM dbo.Credit_Card WHERE CustomerCreditCardNumber='TEST1-3')<>1
 THROW 51006,N'Sai số đếm khi đổi thẻ.',1;
 ROLLBACK;
 PRINT N'Đã đối chiếu dữ liệu và hoàn tác giao dịch thử.';
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
GO

-- E.3: kiểm thử phân xử đồng hạng Q4, chạy sau tất cả các lượt đo.
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRANSACTION;
 -- KH1000 chưa chọn thẻ. Chuyển một đơn từ thẻ 1 sang thẻ 2:
 -- trigger đổi số lần dùng từ 6/4 thành 5/5.
 UPDATE dbo.[Order]
 SET CustomerCreditCardNumber='TEST1000-2', OrderDate='20260101'
 WHERE OrderNumber=1000 AND CustomerIdentifier='KH1000'
   AND CustomerCreditCardNumber='TEST1000-1';

 IF @@ROWCOUNT<>1 OR EXISTS (SELECT 1 FROM dbo.Credit_Card
        WHERE CustomerIdentifier='KH1000' AND PreferredOption=1)
    OR (SELECT COUNT(*) FROM dbo.Credit_Card WHERE CustomerIdentifier='KH1000'
        AND CustomerCreditCardNumber IN ('TEST1000-1','TEST1000-2') AND UsageCount=5)<>2
    THROW 51008,N'Dữ liệu chưa thỏa điều kiện đồng hạng Q4.',1;

 -- Nhận đúng kết quả SELECT của Q4 từ hai thủ tục phục vụ PA1–PA3.
 SELECT TOP (0) c.CustomerIdentifier,c.CustomerName,c.CustomerTelephoneNumber,
    c.CustomerStreetAddress,c.CustomerCity,c.CustomerState,c.CustomerZipCode,
    c.CustomerCreditRating,t.CustomerCreditCardNumber,t.CustomerCreditCardName
 INTO #TieResult
 FROM dbo.Customer c JOIN dbo.Credit_Card t ON t.CustomerIdentifier=c.CustomerIdentifier;

 INSERT INTO #TieResult EXEC dbo.TestAdjusted 'KH1000',1000,1,@OnlyQ4=1;
 IF (SELECT COUNT(*) FROM #TieResult)<>1 OR NOT EXISTS
    (SELECT 1 FROM #TieResult WHERE CustomerCreditCardNumber='TEST1000-2')
    THROW 51009,N'Q4 TestAdjusted chọn sai thẻ khi đồng hạng.',1;

 DELETE FROM #TieResult;
 INSERT INTO #TieResult EXEC dbo.TestOptimized 'KH1000',1000,1,@OnlyQ4=1;
 IF (SELECT COUNT(*) FROM #TieResult)<>1 OR NOT EXISTS
    (SELECT 1 FROM #TieResult WHERE CustomerCreditCardNumber='TEST1000-2')
    THROW 51010,N'Q4 TestOptimized chọn sai thẻ khi đồng hạng.',1;

 ROLLBACK;
 PRINT N'Q4 đạt: hai thẻ cùng dùng 5 lần; cả hai thủ tục chọn TEST1000-2, dùng gần nhất ngày 01/01/2026. Đã hoàn tác.';
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
GO
