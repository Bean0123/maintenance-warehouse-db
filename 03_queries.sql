-- Ερώτημα 1: Ποια είναι όλα τα καταχωρημένα συνεργεία του Τμήματος Συντήρησης;
SELECT
    crew_id,
    name AS crew_name,
    specialty
FROM Crew
ORDER BY crew_id;

-- Ερώτημα 2: Ποια υλικά υπάρχουν στην αποθήκη ανά κατηγορία;
SELECT
    c.name AS category,
    i.item_id,
    i.name AS item_name,
    i.item_type,
    i.unit
FROM Item i
JOIN ItemCategory c ON i.category_id = c.category_id
ORDER BY c.name, i.name;

-- Ερώτημα 3: Ποιος είναι ο διαθέσιμος εξοπλισμός της αποθήκης;
SELECT
    item_id,
    name AS equipment_name,
    category,
    A_available,
    unit
FROM vw_current_stock
WHERE item_type = 'Επιστρεφόμενο'
  AND A_available > 0
ORDER BY name;

-- Ερώτημα 4: Ποιο είναι το τρέχον διαθέσιμο απόθεμα κάθε υλικού;
SELECT
    item_id,
    name AS item_name,
    category,
    A0,
    P_receipts,
    X_charges,
    E_returns,
    A_available,
    unit
FROM vw_current_stock
ORDER BY item_id;

-- Ερώτημα 5: Ποια υλικά χρεώθηκαν σε συγκεκριμένο συνεργείο κατά τη διάρκεια μιας ημέρας;
SELECT
    ch.charge_id,
    ch.charge_date,
    c.name AS crew_name,
    i.name AS item_name,
    cl.qty,
    i.unit,
    ch.notes
FROM ChargeHeader ch
JOIN Crew c ON ch.crew_id = c.crew_id
JOIN ChargeLine cl ON ch.charge_id = cl.charge_id
JOIN Item i ON cl.item_id = i.item_id
WHERE ch.crew_id = 1
  AND ch.charge_date = '2026-10-15';

-- Ερώτημα 6: Ποιος εξοπλισμός δεν έχει ακόμη επιστραφεί και σε ποιο συνεργείο βρίσκεται;
SELECT
    cl.line_id,
    ch.charge_date,
    c.name AS crew_name,
    i.name AS equipment_name,
    cl.qty AS charged_qty,
    COALESCE(SUM(ret.qty), 0) AS returned_qty,
    cl.qty - COALESCE(SUM(ret.qty), 0) AS pending_qty
FROM ChargeLine cl
JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
JOIN Crew c ON ch.crew_id = c.crew_id
JOIN Item i ON cl.item_id = i.item_id
LEFT JOIN ItemReturn ret ON cl.line_id = ret.line_id
WHERE i.item_type = 'Επιστρεφόμενο'
GROUP BY cl.line_id, ch.charge_date, c.name, i.name, cl.qty
HAVING pending_qty > 0
ORDER BY ch.charge_date;

-- Ερώτημα 7: Ποιος εξοπλισμός έχει επιστραφεί τμηματικά;
SELECT
    cl.line_id,
    ch.charge_date,
    c.name AS crew_name,
    i.name AS equipment_name,
    cl.qty AS charged_qty,
    SUM(ret.qty) AS returned_so_far,
    cl.qty - SUM(ret.qty) AS remaining_qty
FROM ChargeLine cl
JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
JOIN Crew c ON ch.crew_id = c.crew_id
JOIN Item i ON cl.item_id = i.item_id
JOIN ItemReturn ret ON cl.line_id = ret.line_id
WHERE i.item_type = 'Επιστρεφόμενο'
GROUP BY cl.line_id, ch.charge_date, c.name, i.name, cl.qty
HAVING SUM(ret.qty) < cl.qty
ORDER BY ch.charge_date;

-- Ερώτημα 8: Ποια υλικά έχουν απόθεμα μικρότερο ή ίσο με το καθορισμένο ελάχιστο απόθεμα;
SELECT
    item_id,
    name,
    category,
    A_available,
    min_stock,
    unit
FROM vw_current_stock
WHERE A_available <= min_stock;

-- Ερώτημα 9: Ποιο είναι το πλήρες ιστορικό κινήσεων ενός συγκεκριμένου υλικού;
SELECT
    r.receipt_date AS move_date,
    1 AS ord,
    'Παραλαβή (+)' AS move_type,
    r.qty,
    COALESCE(r.supplier, '—') AS details
FROM Receipt r
WHERE r.item_id = 1

UNION ALL

SELECT
    ch.charge_date AS move_date,
    2 AS ord,
    'Χρέωση (-)' AS move_type,
    cl.qty,
    c.name AS details
FROM ChargeLine cl
JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
JOIN Crew c ON ch.crew_id = c.crew_id
WHERE cl.item_id = 1

UNION ALL

SELECT
    ret.return_date AS move_date,
    3 AS ord,
    'Επιστροφή (+)' AS move_type,
    ret.qty,
    c.name || ' (' || COALESCE(ret.condition, '—') || ')' AS details
FROM ItemReturn ret
JOIN ChargeLine cl ON ret.line_id = cl.line_id
JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
JOIN Crew c ON ch.crew_id = c.crew_id
WHERE cl.item_id = 1

ORDER BY move_date, ord;

-- Ερώτημα 10: Ποιος εξοπλισμός παραμένει χρεωμένος σε συνεργεία για περισσότερες από επτά ημέρες;
-- Ημερομηνία αναφοράς αναφοράς/έργου: 2026-12-31
SELECT
    cl.line_id,
    ch.charge_date,
    CAST(julianday('2026-12-31') - julianday(ch.charge_date) AS INTEGER) AS days_out,
    c.name AS crew_name,
    i.name AS equipment_name,
    cl.qty - COALESCE(SUM(ret.qty), 0) AS pending_qty
FROM ChargeLine cl
JOIN ChargeHeader ch ON cl.charge_id = ch.charge_id
JOIN Crew c ON ch.crew_id = c.crew_id
JOIN Item i ON cl.item_id = i.item_id
LEFT JOIN ItemReturn ret ON cl.line_id = ret.line_id
WHERE i.item_type = 'Επιστρεφόμενο'
GROUP BY cl.line_id, ch.charge_date, c.name, i.name, cl.qty
HAVING pending_qty > 0
   AND julianday('2026-12-31') - julianday(ch.charge_date) > 7
ORDER BY days_out DESC;