-- =================================================================
-- 1. KHỞI TẠO CẤU TRÚC BẢNG VÀ DỮ LIỆU MẪU BAN ĐẦU
-- =================================================================
DROP TABLE IF EXISTS Patient_Invoices;
DROP TABLE IF EXISTS Wallets;

-- Tạo bảng Ví điện tử của bệnh nhân
CREATE TABLE Wallets (
    patient_id INT PRIMARY KEY,
    balance DECIMAL(18,2) NOT NULL
);

-- Tạo bảng Quản lý nợ viện phí
CREATE TABLE Patient_Invoices (
    patient_id INT PRIMARY KEY,
    total_due DECIMAL(18,2) NOT NULL
);

-- Chèn dữ liệu mẫu: Bệnh nhân số 777 đang có 200.000đ trong ví và nợ viện phí 500.000đ
INSERT INTO Wallets (patient_id, balance) VALUES (777, 200000.00);
INSERT INTO Patient_Invoices (patient_id, total_due) VALUES (777, 500000.00);


-- =================================================================
-- 2. TRIỂN KHAI STORED PROCEDURE (THEO CHIẾN LƯỢC 2)
-- =================================================================
DROP PROCEDURE IF EXISTS ProcessOneTouchPayment;

DELIMITER //
CREATE PROCEDURE ProcessOneTouchPayment(
    IN p_patient_id INT,
    IN p_amount DECIMAL(18,2),
    OUT p_status_message VARCHAR(255)
)
BEGIN
    -- Khai báo biến chứa số dư ví hiện tại
    DECLARE v_current_balance DECIMAL(18,2);

    -- MỐC BẪY LỖI HỆ THỐNG: Đề phòng sự cố sập mạng, treo máy giữa chừng
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK; -- Hoàn nguyên mọi thứ nếu có lỗi hệ thống phát sinh đột ngột
        SET p_status_message = 'Lỗi hệ thống: Giao dịch thất bại do sự cố bất ngờ!';
    END;

    -- MỐC KHỞI TẠO: Bắt đầu giao dịch an toàn
    START TRANSACTION;

    -- KIỂM TRA TRƯỜNG HỢP 3: Số tiền thanh toán đầu vào là số âm hoặc bằng 0
    IF p_amount <= 0 THEN
        SET p_status_message = 'Lỗi: Số tiền thanh toán phải lớn hơn 0!';
        ROLLBACK; -- Chủ động hoàn tác
        
    ELSE
        -- Lấy số dư ví hiện tại của bệnh nhân
        SELECT balance INTO v_current_balance FROM Wallets WHERE patient_id = p_patient_id;

        -- Kiểm tra nếu không tồn tại tài khoản ví của bệnh nhân này
        IF v_current_balance IS NULL THEN
            SET p_status_message = 'Lỗi: Không tìm thấy thông tin ví của bệnh nhân!';
            ROLLBACK;
            
        -- KIỂM TRA TRƯỜNG HỢP 2: Số dư ví không đủ để thanh toán
        ELIF v_current_balance < p_amount THEN
            SET p_status_message = 'Lỗi: Số dư Ví không đủ để thực hiện thanh toán!';
            ROLLBACK; -- Chủ động hoàn tác, bảo vệ tài khoản không bị âm tiền
            
        ELSE
            -- TRƯỜNG HỢP 1: Hợp lệ -> Tiến hành cập nhật đồng bộ dữ liệu
            
            -- Thao tác 1: Trừ tiền trong Ví
            UPDATE Wallets 
            SET balance = balance - p_amount 
            WHERE patient_id = p_patient_id;

            -- Thao tác 2: Giảm trừ khoản nợ tương ứng
            UPDATE Patient_Invoices 
            SET total_due = total_due - p_amount 
            WHERE patient_id = p_patient_id;

            -- MỐC XÁC NHẬN: Lưu vĩnh viễn thay đổi vào DB
            COMMIT;
            SET p_status_message = 'Đã thanh toán thành công!';
        END IF;
    END IF;
END //
DELIMITER ;


-- =================================================================
-- 3. NGHIỆM THU & KIỂM THỬ (TEST CASES)
-- =================================================================
-- Khai báo biến để hứng thông báo kết quả hiển thị lên màn hình
SET @thong_bao_he_thong = '';

-- -----------------------------------------------------------------
-- TEST CASE 1: Bẫy lỗi dữ liệu khi truyền vào số tiền là SỐ ÂM (-50.000đ)
-- -----------------------------------------------------------------
CALL ProcessOneTouchPayment(777, -50000.00, @thong_bao_he_thong);
SELECT @thong_bao_he_thong AS 'Trạng thái Case 1'; -- Kết quả mong đợi: "Lỗi: Số tiền thanh toán phải lớn hơn 0!"

-- Kiểm tra DB: Dữ liệu phải giữ nguyên (Ví: 200k, Nợ: 500k)
SELECT * FROM Wallets WHERE patient_id = 777;
SELECT * FROM Patient_Invoices WHERE patient_id = 777;


-- -----------------------------------------------------------------
-- TEST CASE 2: Chặn lỗi khi SỐ DƯ VÍ KHÔNG ĐỦ (Thanh toán 300k trong khi ví chỉ có 200k)
-- -----------------------------------------------------------------
CALL ProcessOneTouchPayment(777, 300000.00, @thong_bao_he_thong);
SELECT @thong_bao_he_thong AS 'Trạng thái Case 2'; -- Kết quả mong đợi: "Lỗi: Số dư Ví không đủ để thực hiện thanh toán!"

-- Kiểm tra DB: Ví tuyệt đối không bị trừ âm, dữ liệu vẫn giữ nguyên trạng
SELECT * FROM Wallets WHERE patient_id = 777;


-- -----------------------------------------------------------------
-- TEST CASE 3: Giao dịch HỢP LỆ (Thanh toán thành công 150.000đ)
-- -----------------------------------------------------------------
CALL ProcessOneTouchPayment(777, 150000.00, @thong_bao_he_thong);
SELECT @thong_bao_he_thong AS 'Trạng thái Case 3'; -- Kết quả mong đợi: "Đã thanh toán thành công!"

-- Kiểm tra DB: Ví giảm còn 50k (200k - 150k), Nợ giảm còn 350k (500k - 150k)
SELECT * FROM Wallets WHERE patient_id = 777;
SELECT * FROM Patient_Invoices WHERE patient_id = 777;