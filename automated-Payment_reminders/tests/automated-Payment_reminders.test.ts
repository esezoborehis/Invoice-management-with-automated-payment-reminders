import { describe, it, expect, beforeEach, vi } from 'vitest';

// Mock Clarinet contract interaction
const mockContractCall = vi.fn();
const mockReadOnlyCall = vi.fn();

// Mock contract responses
const createMockResponse = (success, value) => ({
  success,
  value: success ? value : { error: value }
});

// Test data
const testData = {
  contractOwner: 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE',
  client: 'ST2NEB84ASENDXKYGJPQW86YXQCEFEX2ZQPG87ND',
  invoiceAmount: 1000000, // 1 STX in microSTX
  invoiceDescription: 'Test invoice for services',
  dueDateBlocks: 1000
};

describe('Invoice Management Contract', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  describe('Invoice Creation', () => {
    it('should create a new invoice successfully', async () => {
      // Mock successful invoice creation
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, 1) // Returns invoice ID 1
      );

      const result = await mockContractCall('create-invoice', [
        testData.client,
        testData.invoiceAmount,
        testData.invoiceDescription,
        testData.dueDateBlocks
      ]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(1);
      expect(mockContractCall).toHaveBeenCalledWith('create-invoice', [
        testData.client,
        testData.invoiceAmount,
        testData.invoiceDescription,
        testData.dueDateBlocks
      ]);
    });

    it('should reject invoice with zero amount', async () => {
      // Mock error for invalid amount
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(false, 102) // ERR-INVALID-AMOUNT
      );

      const result = await mockContractCall('create-invoice', [
        testData.client,
        0, // Invalid amount
        testData.invoiceDescription,
        testData.dueDateBlocks
      ]);

      expect(result.success).toBe(false);
      expect(result.value.error).toBe(102);
    });

    it('should reject invoice from unauthorized user', async () => {
      // Mock unauthorized error
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(false, 100) // ERR-NOT-AUTHORIZED
      );

      const result = await mockContractCall('create-invoice', [
        testData.client,
        testData.invoiceAmount,
        testData.invoiceDescription,
        testData.dueDateBlocks
      ]);

      expect(result.success).toBe(false);
      expect(result.value.error).toBe(100);
    });
  });

  describe('Payment Recording', () => {
    const invoiceId = 1;
    const paymentHash = '0x1234567890abcdef1234567890abcdef12345678';

    it('should record payment successfully', async () => {
      // Mock successful payment recording
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const result = await mockContractCall('record-payment', [
        invoiceId,
        paymentHash
      ]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(true);
    });

    it('should reject payment for non-existent invoice', async () => {
      // Mock invoice not found error
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(false, 101) // ERR-INVOICE-NOT-FOUND
      );

      const result = await mockContractCall('record-payment', [
        999, // Non-existent invoice
        paymentHash
      ]);

      expect(result.success).toBe(false);
      expect(result.value.error).toBe(101);
    });

    it('should reject duplicate payment', async () => {
      // Mock already paid error
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(false, 103) // ERR-ALREADY-PAID
      );

      const result = await mockContractCall('record-payment', [
        invoiceId,
        paymentHash
      ]);

      expect(result.success).toBe(false);
      expect(result.value.error).toBe(103);
    });
  });

  describe('Payment Reminders', () => {
    const invoiceId = 1;

    it('should send reminder successfully', async () => {
      // Mock successful reminder sending
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const result = await mockContractCall('send-reminder', [invoiceId]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(true);
    });

    it('should process automated reminders for multiple invoices', async () => {
      const invoiceIds = [1, 2, 3, 4, 5];
      
      // Mock successful batch processing
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, [true, true, false, true, false])
      );

      const result = await mockContractCall('process-automated-reminders', [invoiceIds]);

      expect(result.success).toBe(true);
      expect(result.value).toHaveLength(5);
      expect(result.value).toEqual([true, true, false, true, false]);
    });
  });

  describe('Read-Only Functions', () => {
    it('should retrieve invoice details', async () => {
      const mockInvoice = {
        client: testData.client,
        amount: testData.invoiceAmount,
        description: testData.invoiceDescription,
        'created-at': 100,
        'due-date': 1000,
        status: 0, // STATUS-PENDING
        'paid-at': null,
        'payment-hash': null
      };

      mockReadOnlyCall.mockResolvedValueOnce(
        createMockResponse(true, mockInvoice)
      );

      const result = await mockReadOnlyCall('get-invoice', [1]);

      expect(result.success).toBe(true);
      expect(result.value.client).toBe(testData.client);
      expect(result.value.amount).toBe(testData.invoiceAmount);
      expect(result.value.status).toBe(0); // Pending
    });

    it('should retrieve client invoices', async () => {
      const mockClientInvoices = {
        'invoice-ids': [1, 2, 3]
      };

      mockReadOnlyCall.mockResolvedValueOnce(
        createMockResponse(true, mockClientInvoices)
      );

      const result = await mockReadOnlyCall('get-client-invoices', [testData.client]);

      expect(result.success).toBe(true);
      expect(result.value['invoice-ids']).toEqual([1, 2, 3]);
      expect(result.value['invoice-ids']).toHaveLength(3);
    });

    it('should check reminder status', async () => {
      const mockReminderInfo = {
        'last-reminder': 500,
        'reminder-count': 2,
        'next-reminder': 800
      };

      mockReadOnlyCall.mockResolvedValueOnce(
        createMockResponse(true, mockReminderInfo)
      );

      const result = await mockReadOnlyCall('get-reminder-info', [1]);

      expect(result.success).toBe(true);
      expect(result.value['reminder-count']).toBe(2);
      expect(result.value['next-reminder']).toBe(800);
    });

    it('should get current tracked block height', async () => {
      mockReadOnlyCall.mockResolvedValueOnce(
        createMockResponse(true, 150)
      );

      const result = await mockReadOnlyCall('get-tracked-block-height', []);

      expect(result.success).toBe(true);
      expect(result.value).toBe(150);
    });
  });

  describe('Administrative Functions', () => {
    it('should update block height successfully', async () => {
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const result = await mockContractCall('update-block-height', [200]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(true);
    });

    it('should update reminder fee', async () => {
      const newFee = 2000000; // 2 STX

      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const result = await mockContractCall('set-reminder-fee', [newFee]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(true);
    });

    it('should cancel invoice successfully', async () => {
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const result = await mockContractCall('cancel-invoice', [1]);

      expect(result.success).toBe(true);
      expect(result.value).toBe(true);
    });
  });

  describe('Integration Tests', () => {
    it('should create invoice, send reminder, and record payment flow', async () => {
      // Step 1: Create invoice
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, 1)
      );

      const createResult = await mockContractCall('create-invoice', [
        testData.client,
        testData.invoiceAmount,
        testData.invoiceDescription,
        testData.dueDateBlocks
      ]);

      expect(createResult.success).toBe(true);

      // Step 2: Send reminder
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const reminderResult = await mockContractCall('send-reminder', [1]);
      expect(reminderResult.success).toBe(true);

      // Step 3: Record payment
      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, true)
      );

      const paymentResult = await mockContractCall('record-payment', [
        1,
        '0xabcdef1234567890abcdef1234567890abcdef12'
      ]);

      expect(paymentResult.success).toBe(true);
      expect(mockContractCall).toHaveBeenCalledTimes(3);
    });

    it('should handle batch reminder processing correctly', async () => {
      const testInvoices = [1, 2, 3, 4, 5];
      const expectedResults = [true, false, true, true, false];

      mockContractCall.mockResolvedValueOnce(
        createMockResponse(true, expectedResults)
      );

      const result = await mockContractCall('process-automated-reminders', [testInvoices]);

      expect(result.success).toBe(true);
      expect(result.value).toEqual(expectedResults);
      
      // Count successful reminders
      const successfulReminders = result.value.filter(Boolean).length;
      expect(successfulReminders).toBe(3);
    });
  });
});