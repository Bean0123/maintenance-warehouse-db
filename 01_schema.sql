PRAGMA foreign_keys = ON;

-- 1. Συνεργεία Συντήρησης
CREATE TABLE Crew (
    crew_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name      TEXT NOT NULL UNIQUE,
    specialty TEXT
);

-- 2. Κατηγορίες Υλικών
CREATE TABLE ItemCategory (
    category_id INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT NOT NULL UNIQUE
);

-- 3. Είδη / Υλικά (με ελληνικές τιμές: 'Επιστρεφόμενο' / 'Αναλώσιμο')
CREATE TABLE Item (
    item_id       INTEGER PRIMARY KEY AUTOINCREMENT,
    category_id   INTEGER NOT NULL,
    name          TEXT NOT NULL UNIQUE,
    item_type     TEXT NOT NULL CHECK (item_type IN ('Επιστρεφόμενο', 'Αναλώσιμο')),
    unit          TEXT NOT NULL DEFAULT 'τεμ.',
    initial_stock INTEGER NOT NULL DEFAULT 0 CHECK (initial_stock >= 0),
    min_stock     INTEGER NOT NULL DEFAULT 0 CHECK (min_stock >= 0),
    FOREIGN KEY (category_id) REFERENCES ItemCategory(category_id) ON DELETE RESTRICT
);

-- 4. Παραλαβές Αποθήκης
CREATE TABLE Receipt (
    receipt_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id      INTEGER NOT NULL,
    qty          INTEGER NOT NULL CHECK (qty > 0),
    receipt_date TEXT NOT NULL
        CHECK (date(receipt_date) IS NOT NULL AND date(receipt_date) = receipt_date),
    supplier     TEXT,
    FOREIGN KEY (item_id) REFERENCES Item(item_id) ON DELETE RESTRICT
);

-- 5. Δελτία Χρέωσης (Επικεφαλίδα)
CREATE TABLE ChargeHeader (
    charge_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    crew_id     INTEGER NOT NULL,
    charge_date TEXT NOT NULL
        CHECK (date(charge_date) IS NOT NULL AND date(charge_date) = charge_date),
    notes       TEXT,
    FOREIGN KEY (crew_id) REFERENCES Crew(crew_id) ON DELETE RESTRICT
);

-- 6. Γραμμές Χρέωσης (ένα είδος ανά δελτίο)
CREATE TABLE ChargeLine (
    line_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    charge_id INTEGER NOT NULL,
    item_id   INTEGER NOT NULL,
    qty       INTEGER NOT NULL CHECK (qty > 0),
    UNIQUE (charge_id, item_id),
    FOREIGN KEY (charge_id) REFERENCES ChargeHeader(charge_id) ON DELETE RESTRICT,
    FOREIGN KEY (item_id) REFERENCES Item(item_id) ON DELETE RESTRICT
);

-- 7. Επιστροφές Υλικών (ολικές ή τμηματικές)
CREATE TABLE ItemReturn (
    return_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    line_id     INTEGER NOT NULL,
    qty         INTEGER NOT NULL CHECK (qty > 0),
    return_date TEXT NOT NULL
        CHECK (date(return_date) IS NOT NULL AND date(return_date) = return_date),
    condition   TEXT,
    FOREIGN KEY (line_id) REFERENCES ChargeLine(line_id) ON DELETE RESTRICT
);

-- Ευρετήρια (Indexes)
CREATE INDEX idx_item_category     ON Item(category_id);
CREATE INDEX idx_receipt_item_date ON Receipt(item_id, receipt_date);
CREATE INDEX idx_charge_crew_date  ON ChargeHeader(crew_id, charge_date);
CREATE INDEX idx_chargeline_item   ON ChargeLine(item_id);
CREATE INDEX idx_return_line_date  ON ItemReturn(line_id, return_date);

-- Δυναμική Όψη Αποθέματος: A = A0 + P - X + E
CREATE VIEW vw_current_stock AS
SELECT
    i.item_id,
    i.name,
    c.name AS category,
    i.item_type,
    i.unit,
    i.initial_stock AS A0,
    COALESCE((SELECT SUM(r.qty) FROM Receipt r WHERE r.item_id = i.item_id), 0) AS P_receipts,
    COALESCE((SELECT SUM(cl.qty) FROM ChargeLine cl WHERE cl.item_id = i.item_id), 0) AS X_charges,
    COALESCE((
        SELECT SUM(ret.qty)
        FROM ItemReturn ret
        JOIN ChargeLine cl ON ret.line_id = cl.line_id
        WHERE cl.item_id = i.item_id
    ), 0) AS E_returns,
    i.initial_stock
      + COALESCE((SELECT SUM(r.qty) FROM Receipt r WHERE r.item_id = i.item_id), 0)
      - COALESCE((SELECT SUM(cl.qty) FROM ChargeLine cl WHERE cl.item_id = i.item_id), 0)
      + COALESCE((
          SELECT SUM(ret.qty)
          FROM ItemReturn ret
          JOIN ChargeLine cl ON ret.line_id = cl.line_id
          WHERE cl.item_id = i.item_id
      ), 0) AS A_available,
    i.min_stock
FROM Item i
JOIN ItemCategory c ON i.category_id = c.category_id;

-- Trigger 1: Αποτροπή χρέωσης πέραν του διαθέσιμου αποθέματος
CREATE TRIGGER trg_prevent_overcharge
BEFORE INSERT ON ChargeLine
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Ανεπαρκές διαθέσιμο απόθεμα για το συγκεκριμένο είδος!')
    WHERE NEW.qty > (
        SELECT A_available FROM vw_current_stock WHERE item_id = NEW.item_id
    );
END;

-- Trigger 2: Αποτροπή επιστροφής πέραν της χρεωμένης ποσότητας
CREATE TRIGGER trg_prevent_overreturn
BEFORE INSERT ON ItemReturn
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Η ποσότητα επιστροφής υπερβαίνει τη χρεωμένη ποσότητα!')
    WHERE (
        COALESCE((SELECT SUM(qty) FROM ItemReturn WHERE line_id = NEW.line_id), 0) + NEW.qty
    ) > (
        SELECT qty FROM ChargeLine WHERE line_id = NEW.line_id
    );
END;

-- Trigger 3: Η ημερομηνία επιστροφής δεν μπορεί να προηγείται της χρέωσης
CREATE TRIGGER trg_check_return_date
BEFORE INSERT ON ItemReturn
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Η ημερομηνία επιστροφής δεν μπορεί να προηγείται της ημερομηνίας χρέωσης!')
    WHERE NEW.return_date < (
        SELECT ch.charge_date
        FROM ChargeHeader ch
        JOIN ChargeLine cl ON ch.charge_id = cl.charge_id
        WHERE cl.line_id = NEW.line_id
    );
END;

-- =====================================================================
-- ΕΠΙΠΛΕΟΝ ΜΗΧΑΝΙΣΜΟΙ ΑΚΕΡΑΙΟΤΗΤΑΣ (UPDATE, NO DELETE & DATE CHECK)
-- =====================================================================

-- 4. Απαγόρευση διαγραφής παραλαβής (διατήρηση ιστορικού)
CREATE TRIGGER trg_receipt_no_delete
BEFORE DELETE ON Receipt
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Δεν επιτρέπεται η διαγραφή παραλαβής (διατήρηση ιστορικού)!');
END;

-- 5. Απαγόρευση διαγραφής δελτίου χρέωσης (διατήρηση ιστορικού)
CREATE TRIGGER trg_chargeheader_no_delete
BEFORE DELETE ON ChargeHeader
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Δεν επιτρέπεται η διαγραφή δελτίου χρέωσης (διατήρηση ιστορικού)!');
END;

-- 6. Απαγόρευση διαγραφής γραμμής χρέωσης (διατήρηση ιστορικού)
CREATE TRIGGER trg_chargeline_no_delete
BEFORE DELETE ON ChargeLine
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Δεν επιτρέπεται η διαγραφή γραμμής χρέωσης (διατήρηση ιστορικού)!');
END;

-- 7. Απαγόρευση διαγραφής επιστροφής (διατήρηση ιστορικού)
CREATE TRIGGER trg_itemreturn_no_delete
BEFORE DELETE ON ItemReturn
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Δεν επιτρέπεται η διαγραφή επιστροφής (διατήρηση ιστορικού)!');
END;

-- 8. Έλεγχος ενημέρωσης γραμμής χρέωσης
CREATE TRIGGER trg_chargeline_update
BEFORE UPDATE OF charge_id, item_id, qty ON ChargeLine
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Το δελτίο και το είδος μιας γραμμής χρέωσης δεν αλλάζουν!')
    WHERE NEW.charge_id <> OLD.charge_id OR NEW.item_id <> OLD.item_id;

    SELECT RAISE(ABORT, 'Σφάλμα: Η ποσότητα δεν μπορεί να είναι μικρότερη από τις ήδη καταχωρημένες επιστροφές!')
    WHERE NEW.qty < COALESCE((SELECT SUM(qty) FROM ItemReturn WHERE line_id = OLD.line_id), 0);

    SELECT RAISE(ABORT, 'Σφάλμα: Ανεπαρκές διαθέσιμο απόθεμα για την αύξηση της ποσότητας χρέωσης!')
    WHERE (NEW.qty - OLD.qty) > (SELECT A_available FROM vw_current_stock WHERE item_id = NEW.item_id);
END;

-- 9. Έλεγχος ενημέρωσης επιστροφής
CREATE TRIGGER trg_itemreturn_update
BEFORE UPDATE OF line_id, qty, return_date ON ItemReturn
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Μια επιστροφή δεν μεταφέρεται σε άλλη γραμμή χρέωσης!')
    WHERE NEW.line_id <> OLD.line_id;

    SELECT RAISE(ABORT, 'Σφάλμα: Η συνολική ποσότητα επιστροφής υπερβαίνει τη χρεωμένη!')
    WHERE (
        COALESCE((SELECT SUM(qty) FROM ItemReturn WHERE line_id = NEW.line_id AND return_id <> OLD.return_id), 0) + NEW.qty
    ) > (SELECT qty FROM ChargeLine WHERE line_id = NEW.line_id);

    SELECT RAISE(ABORT, 'Σφάλμα: Η ημερομηνία επιστροφής δεν μπορεί να προηγείται της ημερομηνίας χρέωσης!')
    WHERE NEW.return_date < (
        SELECT ch.charge_date
        FROM ChargeLine cl
        JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
        WHERE cl.line_id = NEW.line_id
    );
END;

-- 10. Έλεγχος ενημέρωσης ημερομηνίας δελτίου χρέωσης
CREATE TRIGGER trg_chargeheader_update_date
BEFORE UPDATE OF charge_date ON ChargeHeader
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Η ημερομηνία χρέωσης δεν μπορεί να είναι μεταγενέστερη υπάρχουσας επιστροφής!')
    WHERE EXISTS (
        SELECT 1
        FROM ChargeLine cl
        JOIN ItemReturn ir ON ir.line_id = cl.line_id
        WHERE cl.charge_id = NEW.charge_id
          AND ir.return_date < NEW.charge_date
    );
END;


-- 11. Διόρθωση παραλαβής: το είδος δεν αλλάζει και το απόθεμα δεν γίνεται αρνητικό
CREATE TRIGGER trg_receipt_update
BEFORE UPDATE OF item_id, qty ON Receipt
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Το είδος μιας παραλαβής δεν αλλάζει!')
    WHERE NEW.item_id <> OLD.item_id;

    SELECT RAISE(ABORT, 'Σφάλμα: Η διόρθωση της παραλαβής θα οδηγούσε σε αρνητικό απόθεμα!')
    WHERE (SELECT A_available FROM vw_current_stock WHERE item_id = NEW.item_id)
          + NEW.qty - OLD.qty < 0;
END;

-- 12. Αλλαγή αρχικού αποθέματος: το απόθεμα δεν γίνεται αρνητικό
CREATE TRIGGER trg_item_update_initial_stock
BEFORE UPDATE OF initial_stock ON Item
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Η αλλαγή του αρχικού αποθέματος θα οδηγούσε σε αρνητικό απόθεμα!')
    WHERE (SELECT A_available FROM vw_current_stock WHERE item_id = NEW.item_id)
          + NEW.initial_stock - OLD.initial_stock < 0;
END;

-- 13. Ο τύπος ενός είδους (Επιστρεφόμενο/Αναλώσιμο) δεν αλλάζει αν υπάρχουν χρεώσεις
CREATE TRIGGER trg_item_update_type
BEFORE UPDATE OF item_type ON Item
BEGIN
    SELECT RAISE(ABORT, 'Σφάλμα: Ο τύπος ενός είδους με χρεώσεις δεν αλλάζει!')
    WHERE NEW.item_type <> OLD.item_type
      AND EXISTS (SELECT 1 FROM ChargeLine WHERE item_id = NEW.item_id);
END;
