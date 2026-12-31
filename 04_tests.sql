PRAGMA foreign_keys = ON;

-- ============================================================================
-- ΤΕΣΤ 1: Επιτυχής χρέωση διαθέσιμου υλικού (Αναμενόμενο: ΕΠΙΤΥΧΙΑ)
-- Σημείωση: Μετά την εκτέλεση/screenshot, πατήστε "Revert Changes"
-- ============================================================================
INSERT INTO ChargeHeader (crew_id, charge_date, notes) VALUES (1, '2026-10-28', 'Test 1');
INSERT INTO ChargeLine (charge_id, item_id, qty) VALUES (last_insert_rowid(), 4, 1);
SELECT item_id, name, A_available FROM vw_current_stock WHERE item_id = 4; -- Πέφτει από 3 σε 2

--Σε περιπτωση ειναι 0 η τι ποτα 
--DELETE FROM ChargeLine WHERE charge_id IN (SELECT charge_id FROM ChargeHeader WHERE notes = 'Test 1');
--DELETE FROM ChargeHeader WHERE notes = 'Test 1';
--SELECT item_id, name, A_available FROM vw_current_stock WHERE item_id = 4;

-- ============================================================================
-- ΤΕΣΤ 2: Απόπειρα χρέωσης > διαθέσιμο απόθεμα (Αναμενόμενο: ΣΦΑΛΜΑ Trigger 1)
-- ============================================================================
INSERT INTO ChargeLine (charge_id, item_id, qty) VALUES (1, 4, 99);
-- Αναμενόμενο μήνυμα: Σφάλμα: Ανεπαρκές διαθέσιμο απόθεμα για το συγκεκριμένο είδος!

-- ============================================================================
-- ΤΕΣΤ 3: Πλήρης επιστροφή εξοπλισμού (Αναμενόμενο: ΕΠΙΤΥΧΙΑ)
-- Σημείωση: Μετά την εκτέλεση/screenshot, πατήστε "Revert Changes"
-- ============================================================================
INSERT INTO ItemReturn (line_id, qty, return_date, condition) VALUES (8, 2, '2026-10-28', 'Καλή');
SELECT cl.line_id, cl.qty AS charged, SUM(r.qty) AS returned, cl.qty - SUM(r.qty) AS pending
FROM ChargeLine cl JOIN ItemReturn r ON cl.line_id = r.line_id
WHERE cl.line_id = 8 GROUP BY cl.line_id; -- returned = 2, pending = 0

-- ============================================================================
-- ΤΕΣΤ 4: Τμηματική επιστροφή εξοπλισμού (Αναμενόμενο: ΕΠΙΤΥΧΙΑ)
-- Σημείωση: Μετά την εκτέλεση/screenshot, πατήστε "Revert Changes"
-- ============================================================================
INSERT INTO ItemReturn (line_id, qty, return_date, condition) VALUES (8, 1, '2026-10-28', 'Καλή');
SELECT cl.line_id, cl.qty AS charged, SUM(r.qty) AS returned, cl.qty - SUM(r.qty) AS pending
FROM ChargeLine cl JOIN ItemReturn r ON cl.line_id = r.line_id
WHERE cl.line_id = 8 GROUP BY cl.line_id; -- returned = 1, pending = 1

-- ============================================================================
-- ΤΕΣΤ 5: Απόπειρα επιστροφής > χρεωμένη ποσότητα (Αναμενόμενο: ΣΦΑΛΜΑ Trigger 2)
-- ============================================================================
INSERT INTO ItemReturn (line_id, qty, return_date, condition) VALUES (1, 2, '2026-10-28', 'Καλή');
-- Αναμενόμενο μήνυμα: Σφάλμα: Η ποσότητα επιστροφής υπερβαίνει τη χρεωμένη ποσότητα!

-- ============================================================================
-- ΤΕΣΤ 6: Απόπειρα καταχώρισης αρνητικής ποσότητας (Αναμενόμενο: ΣΦΑΛΜΑ CHECK)
-- ============================================================================
INSERT INTO Receipt (item_id, qty, receipt_date, supplier) VALUES (1, -5, '2026-10-28', 'Test');
-- Αναμενόμενο μήνυμα: CHECK constraint failed: qty > 0

-- ============================================================================
-- ΤΕΣΤ 7: Απόπειρα χρέωσης σε ανύπαρκτο συνεργείο (Αναμενόμενο: ΣΦΑΛΜΑ FK)
-- ============================================================================
INSERT INTO ChargeHeader (crew_id, charge_date, notes) VALUES (999, '2026-10-28', 'Test');
-- Αναμενόμενο μήνυμα: FOREIGN KEY constraint failed

-- ============================================================================
-- ΤΕΣΤ 8: Ενημέρωση αποθέματος μετά από παραλαβή (Αναμενόμενο: ΕΠΙΤΥΧΙΑ)
-- Σημείωση: Μετά την εκτέλεση/screenshot, πατήστε "Revert Changes"
-- ============================================================================
INSERT INTO Receipt (item_id, qty, receipt_date, supplier) VALUES (10, 10, '2026-10-28', 'Βιομηχανικά Υλικά ΑΕ');
SELECT item_id, name, A_available AS after_qty FROM vw_current_stock WHERE item_id = 10; -- Ανεβαίνει από 15 σε 25

-- ============================================================================
-- ΤΕΣΤ 9 (Bonus): Επιστροφή πριν την ημερομηνία χρέωσης (Αναμενόμενο: ΣΦΑΛΜΑ Trigger 3)
-- ============================================================================
INSERT INTO ItemReturn (line_id, qty, return_date, condition) VALUES (8, 1, '2026-10-10', 'Καλή');
-- Αναμενόμενο μήνυμα: Σφάλμα: Η ημερομηνία επιστροφής δεν μπορεί να προηγείται της ημερομηνίας χρέωσης!

-- =====================================================================
-- BONUS TESTS (10–12): UPDATE, NO DELETE & ISO DATE VALIDATION
-- =====================================================================

-- ΤΕΣΤ 10: Απόπειρα αύξησης ποσότητας χρέωσης πάνω από το διαθέσιμο απόθεμα
-- Αναμενόμενο: Σφάλμα από trg_chargeline_update
UPDATE ChargeLine SET qty = 1000 WHERE line_id = 8;


-- ΤΕΣΤ 11: Απόπειρα διαγραφής παραλαβής (διατήρηση ιστορικού)
-- Αναμενόμενο: Σφάλμα από trg_receipt_no_delete
DELETE FROM Receipt WHERE receipt_id = 5;

-- ΤΕΣΤ 12: Απόπειρα εισαγωγής μη έγκυρης ημερομηνίας ('yesterday')
-- Αναμενόμενο: CHECK constraint failed: date(receipt_date) IS NOT NULL AND date(receipt_date) = receipt_date
INSERT INTO Receipt (item_id, qty, receipt_date, supplier)
VALUES (1, 5, 'yesterday', 'Test Supplier');

-- ΤΕΣΤ 13: Απόπειρα μείωσης ποσότητας παραλαβής ώστε το απόθεμα να γίνει αρνητικό
-- (η παραλαβή 5 είναι 30 τεμ. του είδους 10, ενώ έχουν χρεωθεί 65)
-- Αναμενόμενο: Σφάλμα από trg_receipt_update
UPDATE Receipt SET qty = 1 WHERE receipt_id = 5;

-- ΤΕΣΤ 14: Απόπειρα μηδενισμού αρχικού αποθέματος που οδηγεί σε αρνητικό απόθεμα
-- Αναμενόμενο: Σφάλμα από trg_item_update_initial_stock
UPDATE Item SET initial_stock = 0 WHERE item_id = 10;

-- ΤΕΣΤ 15: Απόπειρα αλλαγής τύπου είδους που έχει ήδη χρεωθεί
-- Αναμενόμενο: Σφάλμα από trg_item_update_type
UPDATE Item SET item_type = 'Αναλώσιμο' WHERE item_id = 1;