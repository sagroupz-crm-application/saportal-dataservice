INSERT INTO stage_master (name, percentage, sort_order, outcome) VALUES
('Created', 5, 1, 'open'),
('Client Visit', 10, 2, 'open'),
('Qualified', 20, 3, 'open'),
('Proposal Sent', 40, 4, 'open'),
('Negotiation', 60, 5, 'open'),
('Closed', 100, 6, 'won'),
('Rejected', 100, 7, 'lost')
ON CONFLICT (name) DO NOTHING;
