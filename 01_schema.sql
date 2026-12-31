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
    FOREIGN KEY (category_id) REFERENCES ItemCategory(category_id)
);

-- 4. Παραλαβές Αποθήκης
CREATE TABLE Receipt (
    receipt_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id      INTEGER NOT NULL,
    qty          INTEGER NOT NULL CHECK (qty > 0),
    receipt_date TEXT NOT NULL,
    supplier     TEXT,
    FOREIGN KEY (item_id) REFERENCES Item(item_id)
);

-- 5. Δελτία Χρέωσης (Επικεφαλίδα)
CREATE TABLE ChargeHeader (
    charge_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    crew_id     INTEGER NOT NULL,
    charge_date TEXT NOT NULL,
    notes       TEXT,
    FOREIGN KEY (crew_id) REFERENCES Crew(crew_id)
);

-- 6. Γραμμές Χρέωσης (ένα είδος ανά δελτίο)
CREATE TABLE ChargeLine (
    line_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    charge_id INTEGER NOT NULL,
    item_id   INTEGER NOT NULL,
    qty       INTEGER NOT NULL CHECK (qty > 0),
    UNIQUE (charge_id, item_id),
    FOREIGN KEY (charge_id) REFERENCES ChargeHeader(charge_id),
    FOREIGN KEY (item_id) REFERENCES Item(item_id)
);

-- 7. Επιστροφές Υλικών (ολικές ή τμηματικές)
CREATE TABLE ItemReturn (
    return_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    line_id     INTEGER NOT NULL,
    qty         INTEGER NOT NULL CHECK (qty > 0),
    return_date TEXT NOT NULL,
    condition   TEXT,
    FOREIGN KEY (line_id) REFERENCES ChargeLine(line_id)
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