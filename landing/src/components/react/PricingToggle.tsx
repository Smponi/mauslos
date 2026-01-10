import { useState } from 'react';
import { motion } from 'framer-motion';
import { PRICING } from '../../lib/constants';

type BillingPeriod = 'monthly' | 'yearly';

export default function PricingToggle() {
  const [period, setPeriod] = useState<BillingPeriod>('yearly');

  const currentPrice = period === 'monthly' ? PRICING.monthly : PRICING.yearly;
  const isYearly = period === 'yearly';

  return (
    <div className="pricing-toggle-wrapper">
      {/* Toggle Switch */}
      <div className="toggle-wrapper">
        <div className="toggle-container">
          <button
            className={`toggle-option ${period === 'monthly' ? 'active' : ''}`}
            onClick={() => setPeriod('monthly')}
          >
            Monthly
          </button>
          <button
            className={`toggle-option ${period === 'yearly' ? 'active' : ''}`}
            onClick={() => setPeriod('yearly')}
          >
            Yearly
          </button>
          <motion.div
            className="toggle-indicator"
            animate={{ x: period === 'monthly' ? 0 : '100%' }}
            transition={{ type: 'spring', stiffness: 500, damping: 30 }}
          />
        </div>
        <span className="savings-badge">Save {PRICING.yearly.savings}%</span>
      </div>

      {/* Pricing Card */}
      <motion.div
        className="pricing-card glass-interactive"
        key={period}
        initial={{ opacity: 0, y: 10 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.2 }}
      >
        <div className="price-display">
          <span className="currency">{currentPrice.currency}</span>
          <span className="amount">{currentPrice.price}</span>
          <span className="period">/{currentPrice.period}</span>
        </div>

        {isYearly && (
          <p className="monthly-equivalent">
            Just {PRICING.yearly.currency}{PRICING.yearly.monthlyEquivalent}/month, billed annually
          </p>
        )}

        <a href="#download" className="button-primary pricing-cta">
          Start 14-Day Free Trial
        </a>

        <p className="pricing-note">
          No credit card required. Cancel anytime.
        </p>
      </motion.div>

      <style>{`
        .pricing-toggle-wrapper {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 2rem;
        }

        .toggle-wrapper {
          display: flex;
          align-items: center;
          gap: 0.75rem;
        }

        .toggle-container {
          position: relative;
          display: grid;
          grid-template-columns: 1fr 1fr;
          padding: 0.25rem;
          background: rgba(255, 255, 255, 0.05);
          border-radius: 10px;
          border: 1px solid rgba(255, 255, 255, 0.1);
        }

        .toggle-option {
          position: relative;
          padding: 0.625rem 1.25rem;
          background: transparent;
          border: none;
          border-radius: 8px;
          color: rgba(255, 255, 255, 0.6);
          font-size: 0.9375rem;
          font-weight: 500;
          cursor: pointer;
          z-index: 1;
          transition: color 0.2s ease;
          white-space: nowrap;
        }

        .toggle-option:hover {
          color: rgba(255, 255, 255, 0.9);
        }

        .toggle-option.active {
          color: white;
        }

        .toggle-indicator {
          position: absolute;
          top: 0.25rem;
          left: 0.25rem;
          width: calc(50% - 0.25rem);
          height: calc(100% - 0.5rem);
          background: rgba(255, 255, 255, 0.1);
          border-radius: 8px;
        }

        .savings-badge {
          padding: 0.375rem 0.625rem;
          background: var(--color-cyan);
          border-radius: 6px;
          font-size: 0.75rem;
          font-weight: 600;
          color: var(--color-bg-dark);
          text-transform: uppercase;
          white-space: nowrap;
        }

        .pricing-card {
          width: 100%;
          max-width: 360px;
          padding: 2rem;
          text-align: center;
        }

        .price-display {
          display: flex;
          align-items: baseline;
          justify-content: center;
          gap: 0.25rem;
          margin-bottom: 0.5rem;
        }

        .currency {
          font-size: 1.5rem;
          font-weight: 600;
          color: var(--color-text-secondary);
        }

        .amount {
          font-size: 4rem;
          font-weight: 700;
          line-height: 1;
          letter-spacing: -0.03em;
        }

        .period {
          font-size: 1.125rem;
          color: var(--color-text-secondary);
        }

        .monthly-equivalent {
          margin: 0 0 1.5rem;
          font-size: 0.875rem;
          color: var(--color-text-muted);
        }

        .pricing-cta {
          width: 100%;
          padding: 1rem;
          font-size: 1rem;
          text-decoration: none;
        }

        .pricing-note {
          margin: 1rem 0 0;
          font-size: 0.8125rem;
          color: var(--color-text-muted);
        }
      `}</style>
    </div>
  );
}
